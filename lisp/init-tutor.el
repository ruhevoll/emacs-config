;;; init-tutor.el --- Study tutor via Grok/Claude CLIs -*- lexical-binding: t; -*-

;;; Commentary:
;; Side Org "Tutor" for note-taking in Org and AUCTeX.
;;
;; While writing a definition or theorem, capture the paragraph / region /
;; math under point, ask Grok (default) or Claude through their subscription
;; CLIs, and show the reply in an Org buffer so LaTeX previews render with
;; the same stack as your notes (org-fragtog / org-latex-preview).
;;
;; Keys (leader a …):
;;   a  ask about this (your own words, no canned template)
;;   f  follow-up (thread)    b  toggle backend (Grok ↔ Claude)
;;   o  open tutor            i  insert last answer into notes
;;   k  clear history
;;
;; Deliberately just one "ask" entry point instead of separate
;; explain/example/check/retry-simpler commands: those used to splice a
;; fixed instruction paragraph in front of whatever you typed. Now the
;; excerpt capture stays automatic but the instruction is always your
;; own wording, verbatim -- say "explain this" or "check my work" (or
;; anything else) in your own phrasing.
;;
;; Backend is the CLI you already pay for (`grok` / `claude -p`), not the
;; pay-per-token HTTP APIs. Tars (SPC o s) remains the org secretary.

;;; Code:

(require 'cl-lib)
(require 'seq)
(require 'subr-x)
(require 'org)
(require 'org-element)

;; `evil-define-key' is a MACRO, not a function -- the `declare-function'
;; that used to be here mis-declared it as one, which is almost
;; certainly how the stale compiled `.elc'/`.eln' for this file ended up
;; broken: without the real macro definition visible at compile time,
;; whatever compiled this file (byte-compile, native-comp) took the
;; false declaration at face value and emitted a plain function call.
;; At runtime that call hit "Invalid function: evil-define-key" and
;; broke boot, since a macro can't be funcalled like that. `require'ing
;; the real thing, like `init-prog.el' does for `eglot' and
;; `init-cpp.el' for `cc-mode', is what actually prevents this
;; recurring on a future recompile.
(require 'evil)
(declare-function evil-local-set-key "evil" (state key def))

(defgroup my-tutor nil
  "Study tutor desk (Grok / Claude CLIs)."
  :group 'applications)

(defconst my/tutor-buffer-name "*Tutor*"
  "Name of the Org tutor transcript buffer.")

(defcustom my/tutor-backend 'grok
  "Active tutor backend: `grok' (default) or `claude'."
  :type '(choice (const grok) (const claude))
  :group 'my-tutor)

(defcustom my/tutor-grok-command "grok"
  "Grok CLI executable name or absolute path."
  :type 'string
  :group 'my-tutor)

(defcustom my/tutor-claude-command "claude"
  "Claude Code CLI executable name or absolute path."
  :type 'string
  :group 'my-tutor)

(defcustom my/tutor-max-context-chars 6000
  "Hard cap on captured note context sent to the model."
  :type 'integer
  :group 'my-tutor)

(defcustom my/tutor-max-history 8
  "Max prior turns kept in the thread (each user/assistant message counts)."
  :type 'integer
  :group 'my-tutor)

(defcustom my/tutor-process-timeout 180
  "Seconds before a hung CLI process is killed."
  :type 'integer
  :group 'my-tutor)

(defcustom my/tutor-side 'right
  "Side window placement for the tutor buffer."
  :type '(choice (const right) (const bottom) (const left))
  :group 'my-tutor)

(defcustom my/tutor-window-width 0.42
  "Fraction of frame width when tutor is on left/right."
  :type 'number
  :group 'my-tutor)

(defcustom my/tutor-window-height 0.35
  "Fraction of frame height when tutor is on bottom."
  :type 'number
  :group 'my-tutor)

(defvar my/tutor--history nil
  "Thread history: list of (role . text) with role `user' or `assistant'.
Newest first.")

(defvar my/tutor--last-context nil
  "Last context plist from `my/tutor--capture-context'.")

(defvar my/tutor--last-answer nil
  "Most recent assistant reply text (post-normalize).")

(defvar my/tutor--status "idle"
  "Short status string shown in the tutor header.")

(defvar my/tutor--process nil
  "Active CLI process, or nil.")

(defvar my/tutor--source-marker nil
  "Marker in the notes buffer where the last ask originated.")

(defvar my/tutor--pending-tmp nil
  "Temp prompt file to delete when the process finishes.")

(defvar my/tutor--timeout-timer nil
  "Timer that kills a hung tutor process.")

;; ---------------------------------------------------------------------
;; Faces
;; ---------------------------------------------------------------------

(defface my/tutor-header
  '((t :inherit bold :height 1.15))
  "Tutor title."
  :group 'my-tutor)

(defface my/tutor-muted
  '((t :foreground "#8A8778"))
  "Secondary tutor text."
  :group 'my-tutor)

(defface my/tutor-user
  '((t :foreground "#6A9BC3" :weight bold))
  "User label in tutor."
  :group 'my-tutor)

(defface my/tutor-bot
  '((t :foreground "#D97757" :weight bold))
  "Tutor/backend label."
  :group 'my-tutor)

(defface my/tutor-ok
  '((t :foreground "#7B9E77"))
  "Success status."
  :group 'my-tutor)

(defface my/tutor-warn
  '((t :foreground "#D4A857" :weight bold))
  "Warning status."
  :group 'my-tutor)

;; ---------------------------------------------------------------------
;; Helpers
;; ---------------------------------------------------------------------

(defun my/tutor--backend-label (&optional backend)
  (pcase (or backend my/tutor-backend)
    ('grok "Grok")
    ('claude "Claude")
    (_ "Tutor")))

(defun my/tutor--home-bin (rel)
  (expand-file-name rel (or (getenv "HOME") "~")))

(defun my/tutor--resolve-command (cmd fallbacks)
  "Resolve CMD to an executable path, trying FALLBACKS."
  (or (and (stringp cmd)
           (file-name-absolute-p cmd)
           (file-executable-p cmd)
           cmd)
      (executable-find cmd)
      (cl-loop for p in fallbacks
               when (and p (file-executable-p p)) return p)
      cmd))

(defun my/tutor--grok-bin ()
  (my/tutor--resolve-command
   my/tutor-grok-command
   (list (my/tutor--home-bin ".grok/bin/grok")
         (my/tutor--home-bin ".local/bin/grok"))))

(defun my/tutor--claude-bin ()
  (my/tutor--resolve-command
   my/tutor-claude-command
   (list (my/tutor--home-bin ".npm-global/bin/claude")
         (my/tutor--home-bin ".local/bin/claude"))))

(defun my/tutor--truncate (s max)
  (let ((s (or s "")))
    (if (<= (length s) max)
        s
      (concat (substring s 0 (max 0 (- max 20)))
              "\n[…truncated for length…]"))))

(defun my/tutor--outline-path ()
  "Org outline path at point, or nil."
  (when (derived-mode-p 'org-mode)
    (org-format-outline-path (org-get-outline-path t t) nil nil " › ")))

(defun my/tutor--line-range (beg end)
  (format "%d–%d"
          (line-number-at-pos beg t)
          (line-number-at-pos (max beg (1- end)) t)))

(defun my/tutor--latex-env-bounds ()
  "Return (BEG . END) of current LaTeX environment, or nil."
  (when (and (derived-mode-p 'latex-mode 'LaTeX-mode)
             (fboundp 'LaTeX-current-environment)
             (fboundp 'LaTeX-find-matching-begin)
             (fboundp 'LaTeX-find-matching-end))
    (let ((env (ignore-errors (LaTeX-current-environment))))
      (when (and env (not (member env '("document" "nil"))))
        (save-excursion
          (ignore-errors
            (LaTeX-find-matching-begin)
            (let ((beg (point)))
              (LaTeX-find-matching-end)
              (cons beg (point)))))))))

(defun my/tutor--org-element-bounds ()
  "Return (BEG END KIND) for a useful Org element at point, or nil."
  (when (derived-mode-p 'org-mode)
    (let* ((el (org-element-context))
           (type (org-element-type el))
           (beg (org-element-property :begin el))
           (end (org-element-property :end el)))
      (cond
       ((memq type '(latex-fragment latex-environment))
        (list beg end (symbol-name type)))
       ((eq type 'src-block)
        (list beg end "src-block"))
       ((eq type 'paragraph)
        (list beg end "paragraph"))
       ((eq type 'headline)
        (let* ((contents-beg (org-element-property :contents-begin el))
               (contents-end (org-element-property :contents-end el)))
          (if (and contents-beg contents-end (< contents-beg contents-end))
              (list contents-beg contents-end "heading-body")
            (list beg end "heading"))))
       ((and beg end (< beg end))
        (list beg end (symbol-name type)))
       (t nil)))))

(defun my/tutor--paragraph-bounds ()
  (save-excursion
    (let* ((end (progn (forward-paragraph) (point)))
           (beg (progn (backward-paragraph) (point))))
      (goto-char beg)
      (skip-chars-forward " \t\n")
      (setq beg (point))
      (goto-char end)
      (skip-chars-backward " \t\n")
      (setq end (point))
      (when (< beg end)
        (cons beg end)))))

(defun my/tutor--capture-context ()
  "Capture context at point/region in the current buffer.
Return a plist: :text :kind :file :lines :heading :mode :beg :end."
  (let* ((file (or buffer-file-name (buffer-name)))
         (mode (symbol-name major-mode))
         (heading (my/tutor--outline-path))
         beg end kind text)
    (cond
     ((use-region-p)
      (setq beg (region-beginning)
            end (region-end)
            kind "region"))
     ((derived-mode-p 'org-mode)
      (pcase-let ((`(,b ,e ,k) (or (my/tutor--org-element-bounds)
                                   '(nil nil nil))))
        (if (and b e)
            (setq beg b end e kind k)
          (pcase-let ((`(,b . ,e) (or (my/tutor--paragraph-bounds)
                                      (cons (point) (point)))))
            (setq beg b end e kind "point")))))
     ((derived-mode-p 'latex-mode 'LaTeX-mode)
      (let ((env (my/tutor--latex-env-bounds))
            (par (my/tutor--paragraph-bounds)))
        (if env
            (setq beg (car env) end (cdr env) kind "latex-env")
          (setq beg (car (or par (cons (point) (min (point-max) (1+ (point))))))
                end (cdr (or par (cons (point) (min (point-max) (1+ (point))))))
                kind "paragraph"))))
     (t
      (pcase-let ((`(,b . ,e) (or (my/tutor--paragraph-bounds)
                                  (cons (point) (min (point-max) (1+ (point)))))))
        (setq beg b end e kind "paragraph"))))
    (setq text (string-trim (buffer-substring-no-properties beg end)))
    (when (string-empty-p text)
      (setq text (string-trim
                  (buffer-substring-no-properties
                   (line-beginning-position)
                   (line-end-position)))
            kind "line"
            beg (line-beginning-position)
            end (line-end-position)))
    (setq text (my/tutor--truncate text my/tutor-max-context-chars))
    (list :text text
          :kind kind
          :file file
          :lines (my/tutor--line-range beg end)
          :heading heading
          :mode mode
          :beg beg
          :end end)))

(defun my/tutor--format-context (ctx)
  "Human-readable context block from CTX plist."
  (format
   (concat
    "LOCATION:\n"
    "  file:    %s\n"
    "  mode:    %s\n"
    "  heading: %s\n"
    "  lines:   %s\n"
    "  kind:    %s\n"
    "\n"
    "--- NOTE EXCERPT (the part the student is stuck on) ---\n"
    "%s\n"
    "--- END EXCERPT ---")
   (or (plist-get ctx :file) "?")
   (or (plist-get ctx :mode) "?")
   (or (plist-get ctx :heading) "(none)")
   (or (plist-get ctx :lines) "?")
   (or (plist-get ctx :kind) "?")
   (or (plist-get ctx :text) "")))

(defun my/tutor--system-prompt ()
  (concat
   "You are a study tutor for a graduate student working through mathematics "
   "and machine learning notes inside Emacs (Org mode or AUCTeX).\n"
   "\n"
   "Goals:\n"
   "- Help them *understand* definitions, theorems, proofs, and examples.\n"
   "- Be clear and precise; prefer insight over verbosity.\n"
   "- Default length: a short explanation (a few paragraphs). Go longer only "
   "if the question needs it or they ask for depth.\n"
   "- When useful, give a low-dimensional concrete example (R, R^2, 2x2).\n"
   "- If their attempt is wrong, correct gently and show the fix.\n"
   "\n"
   "Formatting (critical — answers are rendered as Org with LaTeX preview):\n"
   "- Write in plain text / Org-friendly markup. No chatty preamble.\n"
   "- Use LaTeX math: inline $...$ and display \\[ ... \\] (or $$ ... $$).\n"
   "- Do NOT wrap the whole answer in a markdown code fence.\n"
   "- You may use short lists and *bold* sparingly.\n"
   "- Do not edit files or run tools. Reply with explanation text only.\n"))

(defun my/tutor--intent-prompt (intent question)
  "The user-facing instruction sent to the model: always QUESTION,
verbatim, in the student's own words -- no canned template text gets
spliced in regardless of INTENT. INTENT only distinguishes whether
note context should be (re)captured (see `my/tutor--build-prompt')."
  (let ((q (and question (not (string-empty-p question)) question)))
    (pcase intent
      ('followup
       (or q "Please continue / clarify."))
      (_
       (or q "Please help me understand this.")))))

(defun my/tutor--build-prompt (intent question ctx &optional followup-only)
  "Full prompt string for the CLI.
History is taken *before* the current user turn is pushed."
  (let* ((hist (seq-take my/tutor--history my/tutor-max-history))
         (hist (reverse hist))
         (out (list (my/tutor--system-prompt) "")))
    (unless followup-only
      (setq out
            (append out
                    (list "LIVE NOTE CONTEXT (trust this over earlier chat):"
                          (my/tutor--format-context ctx)
                          ""))))
    (when hist
      (setq out (append out (list "RECENT THREAD:")))
      (dolist (turn hist)
        (setq out
              (append out
                      (list (format "[%s]\n%s"
                                    (if (eq (car turn) 'user) "Student" "Tutor")
                                    (cdr turn))
                            "")))))
    (setq out
          (append out
                  (list "CURRENT REQUEST:"
                        (my/tutor--intent-prompt intent question)
                        ""
                        "Respond now as the tutor.")))
    (mapconcat #'identity out "\n")))

(defun my/tutor--normalize-answer (text)
  "Normalize model TEXT for Org LaTeX preview."
  (let ((s (string-trim (or text ""))))
    (setq s (replace-regexp-in-string
             "<think>\\(?:.\\|\n\\)*?</think>" "" s t t))
    (setq s (replace-regexp-in-string
             "\\`\\s-*```\\(?:org\\|markdown\\|md\\)?\\s-*\n" "" s))
    (setq s (replace-regexp-in-string "\n```\\s-*\\'" "" s))
    (setq s
          (replace-regexp-in-string
           "```\\(?:latex\\|tex\\|math\\)\\s-*\n\\(\\(?:.\\|\n\\)*?\\)```"
           "\\\\[\n\\1\n\\\\]"
           s t))
    (string-trim s)))

(defun my/tutor--push-history (role text)
  (push (cons role text) my/tutor--history)
  (when (> (length my/tutor--history) (* 2 my/tutor-max-history))
    (setq my/tutor--history
          (seq-take my/tutor--history (* 2 my/tutor-max-history)))))

(defun my/tutor-clear-history ()
  "Clear the tutor conversation thread."
  (interactive)
  (setq my/tutor--history nil
        my/tutor--last-answer nil
        my/tutor--status "idle")
  (when (get-buffer my/tutor-buffer-name)
    (my/tutor--render-buffer))
  (message "Tutor history cleared."))

;; ---------------------------------------------------------------------
;; Buffer UI
;; ---------------------------------------------------------------------

(defun my/tutor--header-line ()
  (let* ((backend (my/tutor--backend-label))
         (status my/tutor--status)
         (face (cond
                ((string-match-p "error\\|fail\\|timeout" status) 'my/tutor-warn)
                ((string-match-p "thinking\\|working" status) 'my/tutor-muted)
                (t 'my/tutor-ok))))
    (concat
     "  "
     (propertize "Tutor" 'face 'my/tutor-header)
     (propertize (format "  ·  %s" backend) 'face 'my/tutor-bot)
     (propertize (format "  ·  %s" status) 'face face)
     (propertize "   b backend  i insert  c clear  q quit"
                 'face 'my/tutor-muted))))

(defun my/tutor--setup-keys ()
  (when (fboundp 'evil-local-set-key)
    (evil-local-set-key 'normal (kbd "q") #'my/tutor-quit)
    (evil-local-set-key 'normal (kbd "b") #'my/tutor-toggle-backend)
    (evil-local-set-key 'normal (kbd "i") #'my/tutor-insert-last)
    (evil-local-set-key 'normal (kbd "c") #'my/tutor-clear-history)
    (evil-local-set-key 'normal (kbd "g") #'my/tutor-open))
  (local-set-key (kbd "q") #'my/tutor-quit)
  (local-set-key (kbd "C-c C-b") #'my/tutor-toggle-backend)
  (local-set-key (kbd "C-c C-i") #'my/tutor-insert-last)
  (local-set-key (kbd "C-c C-c") #'my/tutor-clear-history))

(defun my/tutor--ensure-buffer ()
  (let ((buf (get-buffer-create my/tutor-buffer-name)))
    (with-current-buffer buf
      (unless (derived-mode-p 'org-mode)
        (org-mode)
        (when (fboundp 'org-fragtog-mode)
          (org-fragtog-mode 1))
        (setq-local header-line-format
                    '(:eval (my/tutor--header-line)))
        (my/tutor--setup-keys)))
    buf))

(defun my/tutor--display-buffer (buf)
  (let ((alist (pcase my/tutor-side
                 ((or 'right 'left)
                  `((side . ,my/tutor-side)
                    (slot . 1)
                    (window-width . ,my/tutor-window-width)
                    (preserve-size . (t . nil))))
                 ('bottom
                  `((side . bottom)
                    (slot . 1)
                    (window-height . ,my/tutor-window-height)
                    (preserve-size . (nil . t))))
                 (_ `((side . right)
                      (window-width . ,my/tutor-window-width))))))
    (display-buffer
     buf
     `(display-buffer-in-side-window . ,alist))))

(defun my/tutor-open ()
  "Show the tutor buffer."
  (interactive)
  (let ((buf (my/tutor--ensure-buffer)))
    (with-current-buffer buf
      (when (= (buffer-size) 0)
        (my/tutor--render-buffer)))
    (select-window (my/tutor--display-buffer buf))))

(defun my/tutor-quit ()
  "Quit the tutor side window."
  (interactive)
  (when-let ((win (get-buffer-window my/tutor-buffer-name)))
    (quit-window nil win)))

(defun my/tutor--render-buffer ()
  "Rewrite tutor buffer from history (empty state or full rebuild)."
  (let ((buf (my/tutor--ensure-buffer))
        (hist (reverse my/tutor--history)))
    (with-current-buffer buf
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert (propertize "#+title: Study Tutor\n" 'face 'my/tutor-muted))
        (insert (format "#+backend: %s\n\n" (my/tutor--backend-label)))
        (if (null hist)
            (insert
             (propertize
              (concat
               "Ready. From your notes (Org or AUCTeX):\n\n"
               "  SPC a a   ask about this paragraph / region / formula —\n"
               "            in your own words (\"explain this\", \"check my\n"
               "            attempt\", \"give an example\", anything)\n"
               "  SPC a f   follow-up in this thread\n"
               "  SPC a b   toggle Grok ↔ Claude\n"
               "  SPC a i   insert last answer into notes\n"
               "  SPC a k   clear history\n\n"
               "Math in replies is Org LaTeX — previews use your normal stack.\n")
              'face 'my/tutor-muted))
          (dolist (turn hist)
            (let ((role (car turn))
                  (text (cdr turn)))
              (if (eq role 'user)
                  (insert (propertize "** You\n" 'face 'my/tutor-user))
                (insert (propertize
                         (format "** %s\n" (my/tutor--backend-label))
                         'face 'my/tutor-bot)))
              (insert text "\n\n"))))
        (when (and (display-graphic-p) (fboundp 'my/org-refresh-latex-scale))
          (ignore-errors (my/org-refresh-latex-scale)))
        (when (display-graphic-p)
          (ignore-errors (org-latex-preview '(16))))
        (goto-char (point-max))))))

(defun my/tutor--append-turn (role text)
  "Append a ROLE turn with TEXT to the live tutor buffer."
  (let ((buf (my/tutor--ensure-buffer)))
    (with-current-buffer buf
      (let ((inhibit-read-only t)
            (start nil))
        (goto-char (point-max))
        ;; Replace welcome blurb on the first real turn.
        (when (and (null (cdr my/tutor--history))
                   (eq role 'user)
                   (save-excursion
                     (goto-char (point-min))
                     (re-search-forward "Ready\\. From your notes" nil t)))
          (erase-buffer)
          (insert (propertize "#+title: Study Tutor\n" 'face 'my/tutor-muted))
          (insert (format "#+backend: %s\n\n" (my/tutor--backend-label))))
        (goto-char (point-max))
        (if (eq role 'user)
            (insert (propertize "** You\n" 'face 'my/tutor-user))
          (insert (propertize
                   (format "** %s\n" (my/tutor--backend-label))
                   'face 'my/tutor-bot)))
        (setq start (point))
        (insert text "\n\n")
        (when (and (eq role 'assistant) (display-graphic-p))
          (save-excursion
            (goto-char start)
            (ignore-errors (org-latex-preview '(16)))))
        (goto-char (point-max))))
    (when-let ((win (my/tutor--display-buffer buf)))
      (set-window-point win (with-current-buffer buf (point-max))))))

;; ---------------------------------------------------------------------
;; Backend process
;; ---------------------------------------------------------------------

(defun my/tutor--busy-p ()
  (and my/tutor--process (process-live-p my/tutor--process)))

(defun my/tutor--write-prompt-file (prompt)
  (let ((tmp (make-temp-file "emacs-tutor-" nil ".txt")))
    (with-temp-file tmp
      (insert prompt))
    tmp))

(defun my/tutor--cwd-for-context (ctx)
  (let* ((file (plist-get ctx :file))
         (dir (and file
                   (not (string-prefix-p "*" file))
                   (file-name-directory (expand-file-name file)))))
    (or (and dir (file-directory-p dir) dir)
        default-directory)))

(defun my/tutor--command-grok (prompt-file cwd)
  ;; Single-turn headless: no tool loop. Prompt file carries system+context.
  (list (my/tutor--grok-bin)
        "--prompt-file" prompt-file
        "--output-format" "plain"
        "--max-turns" "1"
        "--no-subagents"
        "--cwd" cwd))

(defun my/tutor--command-claude (prompt-file)
  ;; Claude has no --prompt-file; read via shell so long excerpts are safe.
  ;; Prompt must come immediately after -p (a following --tools "" would
  ;; swallow an empty arg and leave -p with no prompt).
  (list "sh" "-c"
        (format
         "exec %s -p \"$(cat %s)\" --output-format text --tools \"\""
         (shell-quote-argument (my/tutor--claude-bin))
         (shell-quote-argument prompt-file))))(defun my/tutor--cancel-timeout ()
  (when (timerp my/tutor--timeout-timer)
    (cancel-timer my/tutor--timeout-timer))
  (setq my/tutor--timeout-timer nil))

(defun my/tutor--start (intent question &optional followup-only)
  "Run a tutor request for INTENT with QUESTION."
  (when (my/tutor--busy-p)
    (user-error "Tutor is already working — wait for *Tutor* to finish"))
  (let* ((src-buf (current-buffer))
         (ctx (if followup-only
                  (or my/tutor--last-context
                      (list :text "(follow-up; no new excerpt)"
                            :kind "followup"
                            :file (or buffer-file-name (buffer-name))
                            :lines "?"
                            :heading (my/tutor--outline-path)
                            :mode (symbol-name major-mode)
                            :beg (point)
                            :end (point)))
                (my/tutor--capture-context)))
         (backend my/tutor-backend)
         (cwd (my/tutor--cwd-for-context ctx))
         (prompt nil)
         (user-visible nil)
         (tmp nil)
         (cmd nil)
         (proc-buf nil)
         (bin nil))
    (setq bin (pcase backend
                ('grok (my/tutor--grok-bin))
                ('claude (my/tutor--claude-bin))
                (_ (user-error "Unknown backend %S" backend))))
    (unless (and bin (file-executable-p bin))
      (user-error
       "%s CLI not found (%s). Install it or set my/tutor-%s-command."
       (my/tutor--backend-label backend)
       (pcase backend ('grok my/tutor-grok-command) (_ my/tutor-claude-command))
       (symbol-name backend)))
    (unless followup-only
      (setq my/tutor--last-context ctx)
      (setq my/tutor--source-marker
            (copy-marker (or (plist-get ctx :beg) (point)) t)))
    ;; Build prompt from history *before* pushing this user turn.
    (setq prompt (my/tutor--build-prompt intent question ctx followup-only))
    (setq user-visible
          (if followup-only
              (my/tutor--intent-prompt intent question)
            (format "[%s · %s · %s]\n\n%s\n\n%s"
                    (file-name-nondirectory (or (plist-get ctx :file) "?"))
                    (or (plist-get ctx :lines) "?")
                    (or (plist-get ctx :kind) "?")
                    (my/tutor--truncate (plist-get ctx :text) 800)
                    (string-trim (my/tutor--intent-prompt intent question)))))
    (my/tutor--push-history 'user user-visible)
    (my/tutor--append-turn 'user user-visible)
    (setq my/tutor--status
          (format "thinking (%s)…" (my/tutor--backend-label backend)))
    (force-mode-line-update t)
    (setq tmp (my/tutor--write-prompt-file prompt))
    (setq my/tutor--pending-tmp tmp)
    (setq cmd (pcase backend
                ('grok (my/tutor--command-grok tmp cwd))
                ('claude (my/tutor--command-claude tmp))))
    (setq proc-buf (generate-new-buffer " *tutor-cli*"))
    (my/tutor--cancel-timeout)
    (setq my/tutor--process
          (make-process
           :name (format "tutor-%s" backend)
           :buffer proc-buf
           :command cmd
           :connection-type 'pipe
           :sentinel #'my/tutor--process-sentinel))
    (when (and my/tutor-process-timeout (> my/tutor-process-timeout 0))
      (let ((p my/tutor--process))
        (setq my/tutor--timeout-timer
              (run-at-time
               my/tutor-process-timeout nil
               (lambda ()
                 (when (and p (process-live-p p))
                   (delete-process p)
                   (setq my/tutor--status "error: timeout")
                   (message "Tutor: timed out after %ss"
                            my/tutor-process-timeout)))))))
    (message "Tutor (%s): thinking…" (my/tutor--backend-label backend))
    (my/tutor-open)
    (when (buffer-live-p src-buf)
      (when-let ((w (get-buffer-window src-buf)))
        (select-window w)))))

(defun my/tutor--process-sentinel (proc _event)
  "Handle completion of tutor PROC."
  (when (memq (process-status proc) '(exit signal))
    (my/tutor--cancel-timeout)
    (let ((out "")
          (err nil)
          (code (process-exit-status proc)))
      (unwind-protect
          (when (buffer-live-p (process-buffer proc))
            (with-current-buffer (process-buffer proc)
              (setq out (string-trim (buffer-string)))))
        (when (buffer-live-p (process-buffer proc))
          (kill-buffer (process-buffer proc)))
        (when my/tutor--pending-tmp
          (ignore-errors (delete-file my/tutor--pending-tmp))
          (setq my/tutor--pending-tmp nil))
        (when (eq my/tutor--process proc)
          (setq my/tutor--process nil)))
      (cond
       ((and (/= code 0) (string-empty-p out))
        (setq err (format "CLI exited %s with no output" code)))
       ((string-empty-p out)
        (setq err "empty response from CLI"))
       (t
        (setq out (my/tutor--normalize-answer out))))
      (if err
          (progn
            (setq my/tutor--status (format "error: %s" err))
            (my/tutor--append-turn
             'assistant
             (propertize (format "Error: %s\n\nRaw output:\n%s"
                                 err
                                 (if (string-empty-p out) "(none)" out))
                         'face 'my/tutor-warn))
            (message "Tutor error: %s" err))
        (setq my/tutor--last-answer out)
        (my/tutor--push-history 'assistant out)
        (setq my/tutor--status "ready")
        (my/tutor--append-turn 'assistant out)
        (message "Tutor (%s): done" (my/tutor--backend-label))))
    (force-mode-line-update t)))

;; ---------------------------------------------------------------------
;; Interactive commands
;; ---------------------------------------------------------------------

(defun my/tutor-toggle-backend ()
  "Toggle tutor backend between Grok and Claude."
  (interactive)
  (setq my/tutor-backend (if (eq my/tutor-backend 'grok) 'claude 'grok))
  (setq my/tutor--status (format "backend → %s" (my/tutor--backend-label)))
  (message "Tutor backend: %s" (my/tutor--backend-label))
  (force-mode-line-update t))

(defun my/tutor-set-backend (backend)
  "Set tutor BACKEND to `grok' or `claude'."
  (interactive
   (list (intern (completing-read "Tutor backend: "
                                  '("grok" "claude") nil t
                                  nil nil (symbol-name my/tutor-backend)))))
  (unless (memq backend '(grok claude))
    (user-error "Backend must be grok or claude"))
  (setq my/tutor-backend backend)
  (message "Tutor backend: %s" (my/tutor--backend-label)))

(defun my/tutor-ask (question)
  "Ask QUESTION (in your own words) about the excerpt at point/region.
This is the tutor's single entry point -- the note excerpt is captured
automatically, but the instruction sent to the model is always exactly
what you type here, verbatim: \"explain this\", \"check my attempt\",
\"give an example\", or anything else, phrased however you like."
  (interactive "sAsk about this: ")
  (my/tutor--start 'ask question))

(defun my/tutor-followup (question)
  "Follow up in the current tutor thread without recapturing notes.
With prefix arg, also re-capture context from point."
  (interactive "sFollow-up: ")
  (my/tutor--start 'followup question (not current-prefix-arg)))

(defun my/tutor-insert-last ()
  "Insert the last tutor answer into the notes buffer."
  (interactive)
  (unless (and my/tutor--last-answer
               (not (string-empty-p my/tutor--last-answer)))
    (user-error "No tutor answer to insert yet"))
  (let* ((target
          (or (and my/tutor--source-marker
                   (marker-buffer my/tutor--source-marker))
              (other-buffer (get-buffer my/tutor-buffer-name) t)
              (current-buffer)))
         (text my/tutor--last-answer))
    (with-current-buffer target
      (when-let ((w (get-buffer-window target)))
        (select-window w))
      (let ((insert-at
             (cond
              ((and my/tutor--last-context
                    (plist-get my/tutor--last-context :end)
                    (eq (marker-buffer my/tutor--source-marker) target))
               (plist-get my/tutor--last-context :end))
              ((and my/tutor--source-marker
                    (eq (marker-buffer my/tutor--source-marker) target))
               my/tutor--source-marker)
              (t (point)))))
        (goto-char insert-at)
        (unless (bolp) (insert "\n"))
        (if (derived-mode-p 'org-mode)
            (insert "\n*** Tutor note\n" text "\n")
          (insert "\n% --- tutor note ---\n" text "\n% --- end tutor ---\n"))
        (when (and (derived-mode-p 'org-mode) (display-graphic-p))
          (ignore-errors (org-latex-preview '(16))))
        (message "Inserted tutor answer into %s" (buffer-name target))))))

;; ---------------------------------------------------------------------
;; Global keys
;; ---------------------------------------------------------------------

(with-eval-after-load 'evil
  (evil-define-key 'normal 'global
    (kbd "<leader>a o") #'my/tutor-open
    (kbd "<leader>a a") #'my/tutor-ask
    (kbd "<leader>a f") #'my/tutor-followup
    (kbd "<leader>a b") #'my/tutor-toggle-backend
    (kbd "<leader>a i") #'my/tutor-insert-last
    (kbd "<leader>a k") #'my/tutor-clear-history))

(provide 'init-tutor)
;;; init-tutor.el ends here
