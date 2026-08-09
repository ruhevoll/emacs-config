;;; init-secretary.el --- Conversational secretary (Grok / Gemini) -*- lexical-binding: t; -*-

;;; Commentary:
;; A small Anthropic-styled chat desk that knows your org world:
;;   · open TODOs / NEXT
;;   · this week's calendar (scheduled timestamps)
;;   · news headlines + optional session notes
;;
;; You talk in plain English.  It can propose (and on confirm, create)
;; real org TODOs and calendar events via the same helpers as the
;; calendar desk (`my/cal--insert-entry-under-heading').
;;
;; Default provider: xAI Grok (cheap mini/fast models).
;;   export XAI_API_KEY=…            ; https://console.x.ai
;;   (setq my/secretary-provider 'xai)
;;   (setq my/secretary-model "grok-3-mini")   ; low-cost default
;;
;; Optional: Gemini
;;   export GEMINI_API_KEY=…
;;   (setq my/secretary-provider 'gemini)
;;   (setq my/secretary-model "gemini-2.5-flash")
;;
;; Keys: SPC o s  ·  dashboard "Tars"  ·  RET send  ·  y apply actions

;;; Code:

(require 'cl-lib)
(require 'seq)
(require 'subr-x)
(require 'json)
(require 'org)
(require 'org-element)

(defconst my/secretary-buffer-name "*secretary*")

(defgroup my-secretary nil
  "Conversational secretary desk."
  :group 'applications)

(defcustom my/secretary-provider 'gemini
  "LLM backend: `gemini' (default) or `xai' (Grok API, separate billing)."
  :type '(choice (const gemini) (const xai))
  :group 'my-secretary)

(defcustom my/secretary-api-key nil
  "API key for the active provider.
xAI: falls back to env XAI_API_KEY / my/secretary-xai-api-key.
Gemini: falls back to GEMINI_API_KEY / GOOGLE_API_KEY."
  :type '(choice (const nil) string)
  :group 'my-secretary)

(defcustom my/secretary-xai-api-key nil
  "Optional dedicated xAI key (preferred over generic my/secretary-api-key)."
  :type '(choice (const nil) string)
  :group 'my-secretary)

(defcustom my/secretary-model "gemini-2.5-flash"
  "Model id for the active provider.
Gemini (default): \"gemini-2.5-flash\".
xAI Grok (needs XAI_API_KEY): \"grok-3-mini\" or \"grok-4-1-fast\"."
  :type 'string
  :group 'my-secretary)

(defcustom my/secretary-xai-base-url "https://api.x.ai/v1"
  "OpenAI-compatible base URL for xAI."
  :type 'string
  :group 'my-secretary)

(defcustom my/secretary-todo-file nil
  "File for new TODOs/events.  Nil → ~/Org/todo.org."
  :type '(choice (const nil) file)
  :group 'my-secretary)

(defcustom my/secretary-max-history 16
  "Max prior turns kept in the chat history sent to the model."
  :type 'integer
  :group 'my-secretary)

(defcustom my/secretary-auto-apply nil
  "If non-nil, apply tool actions without asking.  Default: confirm."
  :type 'boolean
  :group 'my-secretary)

(defvar my/secretary--history nil
  "List of (role . text) with role user|model.")
(defvar my/secretary--pending-actions nil
  "Parsed actions awaiting confirmation.")
(defvar my/secretary--status "idle")
(defvar my/secretary--width 80)
(defvar my/secretary--input ""
  "Draft input line (for multi-line paste we use minibuffer).")
(defvar my/secretary--notes nil
  "Free-form notes the secretary should remember this session.")

;; ---------------------------------------------------------------------
;; Faces
;; ---------------------------------------------------------------------

(defface my/secretary-header
  '((t :inherit bold :height 1.2))
  "Title.")
(defface my/secretary-muted
  '((t :foreground "#8A8778"))
  "Secondary.")
(defface my/secretary-user
  '((t :foreground "#6A9BC3" :weight bold))
  "User label.")
(defface my/secretary-bot
  '((t :foreground "#D97757" :weight bold))
  "Secretary label.")
(defface my/secretary-action
  '((t :foreground "#D4A857"))
  "Proposed action.")
(defface my/secretary-ok
  '((t :foreground "#7B9E77"))
  "Success.")
(defface my/secretary-warn
  '((t :foreground "#D4A857" :weight bold))
  "Warning.")

;; ---------------------------------------------------------------------
;; Key / files
;; ---------------------------------------------------------------------

(defun my/secretary--nonempty (s)
  (and s (stringp s) (not (string-empty-p s)) s))

(defun my/secretary--api-key ()
  "Resolve API key for `my/secretary-provider'.
xAI and Gemini keys are resolved separately so a leftover Gemini key
is never sent to api.x.ai by mistake."
  (pcase my/secretary-provider
    ('xai
     (or (my/secretary--nonempty my/secretary-xai-api-key)
         (getenv "XAI_API_KEY")
         (getenv "xai_api_key")))
    ('gemini
     (or (my/secretary--nonempty my/secretary-api-key)
         (getenv "GEMINI_API_KEY")
         (getenv "GOOGLE_API_KEY")
         (getenv "GOOGLE_GENERATIVE_AI_API_KEY")))
    (_ nil)))

(defun my/secretary--todo-file ()
  (or my/secretary-todo-file
      (expand-file-name "todo.org" (or (bound-and-true-p org-directory)
                                       "~/Org"))))

;; ---------------------------------------------------------------------
;; Context gathering
;; ---------------------------------------------------------------------

(defun my/secretary--today-str ()
  (format-time-string "%Y-%m-%d %A %H:%M"))

(defun my/secretary--collect-todos (&optional limit)
  "Open TODO/NEXT/WAITING headlines from agenda files."
  (let ((limit (or limit 20))
        (out nil))
    (when (boundp 'org-agenda-files)
      (dolist (file (org-agenda-files t))
        (when (and (stringp file)
                   (file-readable-p file)
                   (< (length out) limit))
          (with-current-buffer (find-file-noselect file)
            (org-map-entries
             (lambda ()
               (when (< (length out) limit)
                 (let* ((el (org-element-at-point))
                        (todo (org-element-property :todo-keyword el))
                        (title (org-element-property :raw-value el))
                        (sched (org-entry-get (point) "SCHEDULED"))
                        (dead (org-entry-get (point) "DEADLINE")))
                   (when (member todo '("TODO" "NEXT" "WAITING"))
                     (push (list :todo todo
                                 :title title
                                 :scheduled sched
                                 :deadline dead
                                 :file (file-name-nondirectory file))
                           out)))))
             "TODO=\"TODO\"|TODO=\"NEXT\"|TODO=\"WAITING\""
             'file)))))
    (nreverse out)))

(defun my/secretary--collect-week-events (&optional limit)
  "Scheduled entries with timestamps in the next ~7 days."
  (let ((limit (or limit 30))
        (out nil)
        (now (float-time))
        (horizon (* 7 86400.0)))
    (when (fboundp 'org-map-entries)
      (dolist (file (org-agenda-files t))
        (when (and (stringp file)
                   (file-readable-p file)
                   (< (length out) limit))
          (with-current-buffer (find-file-noselect file)
            (org-map-entries
             (lambda ()
               (when (< (length out) limit)
                 (let* ((title (org-get-heading t t t t))
                        (sched (org-entry-get (point) "SCHEDULED"))
                        (todo (org-get-todo-state))
                        (etime (and sched (org-time-string-to-time sched))))
                   (when (and etime
                              (not (member todo '("DONE" "CANCELLED")))
                              (>= (float-time etime) (- now 86400))
                              (<= (float-time etime) (+ now horizon)))
                     (push (list :title title
                                 :scheduled sched
                                 :todo todo
                                 :file (file-name-nondirectory file))
                           out)))))
             "SCHEDULED<>\"\""
             'file)))))
    (nreverse out)))

(defun my/secretary--mail-snippet ()
  (when (and (fboundp 'my/mail--mu-ready-p)
             (my/mail--mu-ready-p)
             (executable-find "mu"))
    (let ((n (ignore-errors
               (string-to-number
                (string-trim
                 (shell-command-to-string
                  "mu find flag:unread --format=plain --fields=i 2>/dev/null | wc -l"))))))
      (when (and n (> n 0))
        (format "%d unread messages in local mail index" n)))))

(defun my/secretary--news-snippet ()
  "Recent headlines from the news desk cache."
  (cond
   ((fboundp 'my/news-context-for-secretary)
    (my/news-context-for-secretary 28))
   (t nil)))

(defun my/secretary--context-block ()
  "Text block injected into the system prompt."
  (let* ((todos (my/secretary--collect-todos 18))
         (events (my/secretary--collect-week-events 24))
         (mail (my/secretary--mail-snippet))
         (news (my/secretary--news-snippet))
         (lines nil))
    (push (format "Current local time: %s" (my/secretary--today-str)) lines)
    (push (format "User name: %s" (or user-full-name "User")) lines)
    (when my/secretary--notes
      (push (format "Session notes from user:\n%s" my/secretary--notes) lines))
    (push "Open tasks:" lines)
    (if todos
        (dolist (item todos)
          (push (format "  - [%s] %s%s%s"
                        (plist-get item :todo)
                        (plist-get item :title)
                        (if (plist-get item :scheduled)
                            (format "  (sched %s)" (plist-get item :scheduled))
                          "")
                        (if (plist-get item :deadline)
                            (format "  (dead %s)" (plist-get item :deadline))
                          ""))
                lines))
      (push "  (none)" lines))
    (push "Calendar / scheduled this week:" lines)
    (if events
        (dolist (e events)
          (push (format "  - %s  @ %s"
                        (plist-get e :title)
                        (plist-get e :scheduled))
                lines))
      (push "  (nothing scheduled in the next 7 days)" lines))
    (when mail (push (format "Mail: %s" mail) lines))
    (when news
      (push "News feeds (X/RSS — use for briefings when asked):" lines)
      (push news lines))
    (mapconcat #'identity (nreverse lines) "\n")))

(defun my/secretary--system-prompt ()
  (concat
   "You are Tars, Jacob's personal secretary inside Emacs (grad student).\n"
   "Tone: warm like a trusted friend, not a formal assistant — but brief.\n"
   "Default to a few sentences; only go long for an explicit briefing/list\n"
   "request. Use his name occasionally, not every message. No filler.\n"
   "\n"
   "Ground every claim about tasks/schedule/news in LIVE CONTEXT below, not\n"
   "in anything said earlier in this chat. It's rebuilt fresh from his real\n"
   "org files and news cache on every message — if it's not there, it's not\n"
   "pending/happening, regardless of what this conversation said before.\n"
   "\n"
   "New conversation: greet briefly, mention 1-2 real items from LIVE\n"
   "CONTEXT if relevant, offer to help. Never invent context.\n"
   "\n"
   "News/briefing requests: use each item's date + summary in LIVE CONTEXT\n"
   "to say what happened, not just titles; cite sources; group related\n"
   "items. Only from the News feeds section — never invent headlines.\n"
   "Empty cache → say so, suggest SPC o n then U.\n"
   "\n"
   "CRITICAL: You cannot modify org files yourself. The Emacs client applies changes ONLY\n"
   "when you emit a machine-readable ```actions JSON block. If you claim you added or\n"
   "removed something without that block, nothing happens. Always emit the block.\n"
   "\n"
   "When the user wants plans, meetings, flights, TODOs created OR completed/removed,\n"
   "respond with a short natural-language reply AND this fenced JSON block:\n"
   "```actions\n"
   "{\n"
   "  \"actions\": [\n"
   "    {\n"
   "      \"type\": \"todo\",\n"
   "      \"title\": \"short title\",\n"
   "      \"scheduled\": \"YYYY-MM-DD or YYYY-MM-DD HH:MM or null\",\n"
   "      \"deadline\": \"YYYY-MM-DD or null\",\n"
   "      \"state\": \"TODO or NEXT\",\n"
   "      \"body\": \"optional notes\"\n"
   "    },\n"
   "    {\n"
   "      \"type\": \"event\",\n"
   "      \"title\": \"flight or meeting title\",\n"
   "      \"date\": \"YYYY-MM-DD\",\n"
   "      \"start\": \"HH:MM or null for all-day\",\n"
   "      \"end\": \"HH:MM or null\",\n"
   "      \"location\": \"optional airport/place\",\n"
   "      \"description\": \"optional\"\n"
   "    },\n"
   "    {\n"
   "      \"type\": \"done\",\n"
   "      \"title\": \"exact or close match to an existing open task title\"\n"
   "    },\n"
   "    {\n"
   "      \"type\": \"cancel\",\n"
   "      \"title\": \"exact or close match to an existing open task title\"\n"
   "    },\n"
   "    {\n"
   "      \"type\": \"delete\",\n"
   "      \"title\": \"exact or close match — permanently remove heading\"\n"
   "    }\n"
   "  ]\n"
   "}\n"
   "```\n"
   "Rules for actions:\n"
   "- Flight/train/meeting with a day+time → event. Plain task → todo.\n"
   "- Finished/done/remove from list → done (prefer over delete). Cancel/drop → cancel or delete.\n"
   "- Copy titles for done/cancel/delete from LIVE CONTEXT as closely as possible.\n"
   "- \"Remove/cancel/finish all the X ones\" → one action per matching entry\n"
   "  actually listed under Open tasks, not one vague group action. No match\n"
   "  there → say so plainly, don't imply there's still a pile of them.\n"
   "- Ambiguous → ask, emit no actions yet. Dates relative to Current local time.\n"
   "- Never invent items. Reply with the real titles you acted on, not reassurance.\n"
   "\n"
   "=== LIVE CONTEXT ===\n"
   (my/secretary--context-block)
   "\n=== END CONTEXT ===\n"))

;; ---------------------------------------------------------------------
;; LLM backends (xAI Grok default, Gemini optional)
;; ---------------------------------------------------------------------

(defun my/secretary--history-openai ()
  "OpenAI-style messages list (system + turns) for xAI chat/completions."
  (let ((msgs (list `((role . "system")
                      (content . ,(my/secretary--system-prompt))))))
    (dolist (turn (last my/secretary--history my/secretary-max-history))
      (let ((role (car turn))
            (text (cdr turn)))
        (push `((role . ,(if (eq role 'user) "user" "assistant"))
                (content . ,text))
              msgs)))
    (nreverse msgs)))

(defun my/secretary--history-gemini ()
  "Gemini `contents' array from history."
  (mapcar
   (lambda (turn)
     (let ((role (car turn))
           (text (cdr turn)))
       `((role . ,(if (eq role 'user) "user" "model"))
         (parts . [((text . ,text))]))))
   (last my/secretary--history my/secretary-max-history)))

(defun my/secretary--extract-openai-text (json)
  "Pull assistant text from OpenAI-compatible JSON alist."
  (let* ((choices (or (alist-get 'choices json)
                      (alist-get "choices" json nil nil #'equal)))
         (c0 (car choices))
         (msg (or (alist-get 'message c0)
                  (alist-get "message" c0 nil nil #'equal)))
         (content (or (alist-get 'content msg)
                      (alist-get "content" msg nil nil #'equal))))
    (cond
     ((stringp content) content)
     ((listp content) ;; rare multimodal array
      (mapconcat
       (lambda (p)
         (or (alist-get 'text p)
             (alist-get "text" p nil nil #'equal)
             ""))
       content ""))
     (t nil))))

(defun my/secretary--extract-gemini-text (candidates)
  (let* ((c0 (car candidates))
         (content (alist-get 'content c0))
         (parts (alist-get 'parts content))
         (texts
          (cl-loop for p in parts
                   for txt = (or (alist-get 'text p)
                                 (alist-get "text" p nil nil #'equal))
                   when txt collect txt)))
    (mapconcat #'identity texts "")))

(defun my/secretary--call-llm (callback)
  "Dispatch to the active provider; CALLBACK gets (text err)."
  (pcase my/secretary-provider
    ('xai (my/secretary--call-xai callback))
    ('gemini (my/secretary--call-gemini callback))
    (_ (funcall callback nil (format "Unknown provider %S" my/secretary-provider)))))

(defun my/secretary--call-xai (callback)
  "Async xAI chat/completions (OpenAI-compatible)."
  (let ((key (my/secretary--api-key)))
    (unless key
      (setq my/secretary--status "no API key")
      (user-error
       "Set XAI_API_KEY or my/secretary-xai-api-key (https://console.x.ai)"))
    (let* ((url (concat (string-trim-right my/secretary-xai-base-url "/")
                        "/chat/completions"))
           (payload
            (json-encode
             `((model . ,my/secretary-model)
               (temperature . 0.6)
               (max_tokens . 2048)
               (messages . ,(vconcat (my/secretary--history-openai))))))
           (tmp (make-temp-file "sec-xai-" nil ".json"))
           (buf (generate-new-buffer " *secretary-http*")))
      (with-temp-file tmp (insert payload))
      (setq my/secretary--status "thinking…")
      (when (get-buffer-window my/secretary-buffer-name)
        (my/secretary-open))
      (when (fboundp 'my/secretary--maybe-refresh-dashboard)
        (my/secretary--maybe-refresh-dashboard))
      (make-process
       :name "secretary-xai"
       :buffer buf
       :command
       (list "curl" "-sS" "--max-time" "90"
             "-H" "Content-Type: application/json"
             "-H" (concat "Authorization: Bearer " key)
             "-X" "POST"
             "--data-binary" (concat "@" tmp)
             url)
       :sentinel
       (lambda (proc _ev)
         (when (memq (process-status proc) '(exit signal))
           (let ((text nil)
                 (err nil))
             (unwind-protect
                 (with-current-buffer (process-buffer proc)
                   (goto-char (point-min))
                   (condition-case e
                       (let* ((json (json-parse-buffer :object-type 'alist
                                                       :array-type 'list
                                                       :null-object nil
                                                       :false-object nil))
                              (err-obj (or (alist-get 'error json)
                                           (alist-get "error" json nil nil #'equal))))
                         (if err-obj
                             (setq err
                                   (or (alist-get 'message err-obj)
                                       (alist-get "message" err-obj nil nil #'equal)
                                       (format "%S" err-obj)))
                           (setq text (my/secretary--extract-openai-text json))
                           (unless (and text (not (string-empty-p text)))
                             (setq err "empty response from xAI"))))
                     (error (setq err (format "parse: %s" e)))))
               (when (buffer-live-p (process-buffer proc))
                 (kill-buffer (process-buffer proc)))
               (ignore-errors (delete-file tmp)))
             (setq my/secretary--status (if err "error" "ready"))
             (funcall callback text err))))))))

(defun my/secretary--call-gemini (callback)
  "Async Gemini generateContent."
  (let ((key (my/secretary--api-key)))
    (unless key
      (setq my/secretary--status "no API key")
      (user-error
       "Set GEMINI_API_KEY or my/secretary-api-key (Google AI Studio)"))
    (let* ((url (format
                 "https://generativelanguage.googleapis.com/v1beta/models/%s:generateContent?key=%s"
                 my/secretary-model
                 (url-hexify-string key)))
           (payload
            (json-encode
             `((system_instruction
                . ((parts . [((text . ,(my/secretary--system-prompt)))])))
               (contents . ,(vconcat (my/secretary--history-gemini)))
               (generationConfig
                . ((temperature . 0.6)
                   (maxOutputTokens . 2048))))))
           (tmp (make-temp-file "sec-gemini-" nil ".json"))
           (buf (generate-new-buffer " *secretary-http*")))
      (with-temp-file tmp (insert payload))
      (setq my/secretary--status "thinking…")
      (when (get-buffer-window my/secretary-buffer-name)
        (my/secretary-open))
      (when (fboundp 'my/secretary--maybe-refresh-dashboard)
        (my/secretary--maybe-refresh-dashboard))
      (make-process
       :name "secretary-gemini"
       :buffer buf
       :command
       (list "curl" "-sS" "--max-time" "90"
             "-H" "Content-Type: application/json"
             "-X" "POST"
             "--data-binary" (concat "@" tmp)
             url)
       :sentinel
       (lambda (proc _ev)
         (when (memq (process-status proc) '(exit signal))
           (let ((text nil)
                 (err nil))
             (unwind-protect
                 (with-current-buffer (process-buffer proc)
                   (goto-char (point-min))
                   (condition-case e
                       (let* ((json (json-parse-buffer :object-type 'alist
                                                       :array-type 'list
                                                       :null-object nil
                                                       :false-object nil))
                              (err-obj (alist-get 'error json))
                              (cands (alist-get 'candidates json)))
                         (if err-obj
                             (setq err (or (alist-get 'message err-obj)
                                           (format "%S" err-obj)))
                           (setq text
                                 (my/secretary--extract-gemini-text cands))))
                     (error (setq err (format "parse: %s" e)))))
               (when (buffer-live-p (process-buffer proc))
                 (kill-buffer (process-buffer proc)))
               (ignore-errors (delete-file tmp)))
             (setq my/secretary--status (if err "error" "ready"))
             (funcall callback text err))))))))

;; ---------------------------------------------------------------------
;; Action parse / apply
;; ---------------------------------------------------------------------

(defun my/secretary--parse-actions-json (raw)
  "Parse RAW JSON string into a list of action alists."
  (let* ((raw (string-trim (or raw "")))
         (parsed (ignore-errors
                   (json-parse-string raw
                                      :object-type 'alist
                                      :array-type 'list
                                      :null-object nil
                                      :false-object nil))))
    (cond
     ((null parsed) nil)
     ((vectorp parsed) (append parsed nil))
     ((and (listp parsed) (assq 'actions parsed))
      (let ((a (alist-get 'actions parsed)))
        (if (vectorp a) (append a nil) a)))
     ((and (listp parsed) (alist-get "actions" parsed nil nil #'equal))
      (let ((a (alist-get "actions" parsed nil nil #'equal)))
        (if (vectorp a) (append a nil) a)))
     ((and (listp parsed) (alist-get 'type parsed)) (list parsed))
     ((and (listp parsed) (alist-get "type" parsed nil nil #'equal))
      (list parsed))
     (t nil))))

(defun my/secretary--extract-fenced (text lang)
  "Return (BEFORE INNER AFTER) for first ```LANG ... ``` fence in TEXT, or nil.
LANG may be nil to match a generic ``` fence."
  (let* ((open (if lang (concat "```" lang) "```"))
         (start (string-search open text)))
    (when start
      (let* ((after-open (+ start (length open)))
             (n (length text))
             (i after-open))
        (while (and (< i n) (memq (aref text i) '(?\s ?\t ?\r)))
          (setq i (1+ i)))
        (when (and (< i n) (eq (aref text i) ?\n))
          (setq i (1+ i)))
        (let ((close (string-search "```" text i)))
          (when close
            (list (substring text 0 start)
                  (substring text i close)
                  (substring text (+ close 3)))))))))

(defun my/secretary--balanced-json-object (text start)
  "Return substring of TEXT starting at START for one balanced {...} object."
  (when (and start
             (< start (length text))
             (eq (aref text start) ?{))
    (let ((i (1+ start))
          (n (length text))
          (depth 1)
          (in-str nil)
          (escape nil))
      (while (and (< i n) (> depth 0))
        (let ((c (aref text i)))
          (cond
           (escape
            (setq escape nil))
           ((and in-str (eq c ?\\))
            (setq escape t))
           ((eq c ?\")
            (setq in-str (not in-str)))
           ((not in-str)
            (cond
             ((eq c ?{) (setq depth (1+ depth)))
             ((eq c ?}) (setq depth (1- depth))))))
          (setq i (1+ i))))
      (when (zerop depth)
        (substring text start i)))))

(defun my/secretary--try-bare-actions-json (text)
  "If TEXT contains a bare {\"actions\":...} object, return (REPLY . ACTIONS)."
  (let ((idx (string-search "\"actions\"" text)))
    (when idx
      (let* ((search-from (max 0 (- idx 80)))
             (start (string-match "{" text search-from))
             (raw (and start
                       (<= start idx)
                       (my/secretary--balanced-json-object text start)))
             (actions (and raw (my/secretary--parse-actions-json raw))))
        (when actions
          (cons
           (string-trim
            (concat (substring text 0 start)
                    (substring text (+ start (length raw)))))
           actions))))))

(defun my/secretary--split-actions (text)
  "Return (REPLY . ACTIONS-LIST) from model TEXT.
Accepts ```actions / ```json fences, or a bare {\"actions\":...} object."
  (let ((text (or text ""))
        (reply text)
        (actions nil)
        (block nil)
        (bare nil))
    (setq block
          (or (my/secretary--extract-fenced text "actions")
              (my/secretary--extract-fenced text "json")
              (let ((b (my/secretary--extract-fenced text nil)))
                (and b (string-match-p "actions" (nth 1 b)) b))))
    (when block
      (setq actions (my/secretary--parse-actions-json (nth 1 block)))
      (when actions
        (setq reply (string-trim (concat (nth 0 block) (nth 2 block))))))
    (unless actions
      (setq bare (my/secretary--try-bare-actions-json text))
      (when bare
        (setq reply (car bare)
              actions (cdr bare))))
    (cons (string-trim (or reply text)) actions)))

(defun my/secretary--parse-date (s)
  "Parse YYYY-MM-DD or org-ish date to time value, or nil."
  (when (and s (stringp s) (not (string-empty-p s)))
    (cond
     ((string-match "\\`\\([0-9]\\{4\\}\\)-\\([0-9]\\{2\\}\\)-\\([0-9]\\{2\\}\\)" s)
      (encode-time 0 0 0
                   (string-to-number (match-string 3 s))
                   (string-to-number (match-string 2 s))
                   (string-to-number (match-string 1 s))))
     (t
      (ignore-errors (org-read-date nil t s))))))

(defun my/secretary--hhmm-p (s)
  (and s (string-match-p "\\`[0-2]?[0-9]:[0-5][0-9]\\'" s)))

(defun my/secretary--act-get (act key)
  "Get KEY from action ACT (symbol or string key)."
  (or (alist-get key act)
      (alist-get (if (symbolp key) (symbol-name key) key)
                 act nil nil #'equal)))

(defun my/secretary--apply-action (act)
  "Apply one action alist.  Return status string."
  (let ((type (format "%s" (or (my/secretary--act-get act 'type) ""))))
    (setq type (downcase type))
    (cond
     ((member type '("todo" "task"))
      (my/secretary--apply-todo act))
     ((member type '("event" "calendar" "flight" "meeting"))
      (my/secretary--apply-event act))
     ((member type '("done" "complete" "finish" "finished"))
      (my/secretary--apply-todo-state act "DONE"))
     ((member type '("cancel" "cancelled" "canceled" "drop"))
      (my/secretary--apply-todo-state act "CANCELLED"))
     ((member type '("delete" "remove" "kill"))
      (my/secretary--apply-todo-delete act))
     (t (format "skip unknown type %S" type)))))

(defun my/secretary--find-heading (title)
  "Find org heading matching TITLE in agenda files.
Return (buffer . point) or nil.  Exact match first, then substring."
  (let* ((title (string-trim (or title "")))
         (title-re (regexp-quote title))
         (found nil))
    (when (not (string-empty-p title))
      (dolist (file (org-agenda-files t))
        (when (and (null found) (stringp file) (file-readable-p file))
          (with-current-buffer (find-file-noselect file)
            (org-with-wide-buffer
             (goto-char (point-min))
             ;; Exact headline text
             (when (re-search-forward
                    (format "^\\*+\\(?: +\\(?:TODO\\|NEXT\\|WAITING\\|DONE\\|CANCELLED\\)\\)? +%s[ \t]*$"
                            title-re)
                    nil t)
               (setq found (cons (current-buffer) (line-beginning-position))))
             (unless found
               (goto-char (point-min))
               (when (re-search-forward
                      (format "^\\*+\\(?: +\\(?:TODO\\|NEXT\\|WAITING\\|DONE\\|CANCELLED\\)\\)? +.*%s"
                              title-re)
                      nil t)
                 (setq found (cons (current-buffer) (line-beginning-position))))))))))
    found))

(defun my/secretary--apply-todo-state (act state)
  "Set TODO STATE on heading matching ACT title."
  (let* ((title (my/secretary--act-get act 'title))
         (hit (my/secretary--find-heading title)))
    (if (not hit)
        (format "no match for “%s” (wanted %s)" title state)
      (with-current-buffer (car hit)
        (goto-char (cdr hit))
        (org-todo state)
        (save-buffer)
        (format "%s “%s”" state title)))))

(defun my/secretary--apply-todo-delete (act)
  "Delete heading matching ACT title."
  (let* ((title (my/secretary--act-get act 'title))
         (hit (my/secretary--find-heading title)))
    (if (not hit)
        (format "no match to delete “%s”" title)
      (with-current-buffer (car hit)
        (goto-char (cdr hit))
        (org-back-to-heading t)
        (org-cut-subtree)
        (save-buffer)
        (format "deleted “%s”" title)))))

(defun my/secretary--apply-todo (act)
  (let* ((title (or (my/secretary--act-get act 'title) "Untitled"))
         (state (or (my/secretary--act-get act 'state) "TODO"))
         (body (my/secretary--act-get act 'body))
         (sched (my/secretary--act-get act 'scheduled))
         (file (my/secretary--todo-file))
         (ts nil))
    (when (and sched (not (eq sched :null)) (not (equal sched "null")))
      (let* ((s (format "%s" sched))
             (date (my/secretary--parse-date s))
             (time (when (string-match "\\([0-2]?[0-9]:[0-5][0-9]\\)" s)
                     (match-string 1 s))))
        (when date
          (setq ts
                (if (fboundp 'my/cal--build-timestamp)
                    (my/cal--build-timestamp date time nil nil)
                  (format "<%s%s>"
                          (format-time-string "%Y-%m-%d %a" date)
                          (if time (concat " " time) "")))))))
    (require 'init-calendar nil t)
    (if (fboundp 'my/cal--insert-entry-under-heading)
        (progn
          (my/cal--insert-entry-under-heading
           file "Tasks" title
           (or ts
               (format "<%s>" (format-time-string "%Y-%m-%d %a")))
           body nil)
          (when (and state (not (equal (format "%s" state) "TODO")))
            (with-current-buffer (find-file-noselect file)
              (goto-char (point-max))
              (when (re-search-backward
                     (format "^\\*\\* TODO %s$" (regexp-quote title)) nil t)
                (org-todo state)
                (save-buffer))))
          (format "TODO “%s” → %s" title (file-name-nondirectory file)))
      (with-current-buffer (find-file-noselect file)
        (goto-char (point-max))
        (insert (format "\n* %s %s\n" state title))
        (when ts (insert (format "SCHEDULED: %s\n" ts)))
        (when body (insert body "\n"))
        (save-buffer)
        (format "TODO “%s” → %s" title (file-name-nondirectory file))))))

(defun my/secretary--apply-event (act)
  (let* ((title (or (my/secretary--act-get act 'title) "Event"))
         (date-s (my/secretary--act-get act 'date))
         (start (my/secretary--act-get act 'start))
         (end (my/secretary--act-get act 'end))
         (loc (my/secretary--act-get act 'location))
         (desc (my/secretary--act-get act 'description))
         (date (my/secretary--parse-date (format "%s" (or date-s ""))))
         (file (my/secretary--todo-file)))
    (if (not date)
        (format "event “%s”: bad date %S" title date-s)
      (when (or (eq start :null) (equal start "null") (equal start ""))
        (setq start nil))
      (when (or (eq end :null) (equal end "null") (equal end ""))
        (setq end nil))
      (when (and start (not (my/secretary--hhmm-p (format "%s" start))))
        (setq start nil))
      (when (and end (not (my/secretary--hhmm-p (format "%s" end))))
        (setq end nil))
      (when start (setq start (format "%s" start)))
      (when end (setq end (format "%s" end)))
      (require 'init-calendar nil t)
      (let ((ts (if (fboundp 'my/cal--build-timestamp)
                    (my/cal--build-timestamp date start end nil)
                  (format "<%s%s>"
                          (format-time-string "%Y-%m-%d %a" date)
                          (cond ((and start end) (format " %s-%s" start end))
                                (start (format " %s" start))
                                (t ""))))))
        (if (fboundp 'my/cal--insert-entry-under-heading)
            (my/cal--insert-entry-under-heading
             file "Tasks" title ts desc loc)
          (with-current-buffer (find-file-noselect file)
            (goto-char (point-max))
            (insert (format "\n* TODO %s\nSCHEDULED: %s\n" title ts))
            (save-buffer)))
        ;; Remember so we can jump the calendar week after apply.
        (setq my/secretary--last-event-time date)
        (format "event “%s” %s" title ts)))))

(defvar my/secretary--last-event-time nil
  "Time value of last applied event date (for calendar jump).")

(defun my/secretary-apply-pending (&optional no-prompt)
  "Apply pending actions.  With confirmation unless NO-PROMPT."
  (interactive)
  (unless my/secretary--pending-actions
    (user-error "No pending actions — ask again so Tars proposes a block"))
  (let ((n (length my/secretary--pending-actions)))
    (when (or no-prompt
              (y-or-n-p (format "Apply %d Tars action(s) to org/calendar? " n)))
      (let ((results nil))
        (setq my/secretary--last-event-time nil)
        (dolist (act my/secretary--pending-actions)
          (push (my/secretary--apply-action act) results))
        (setq my/secretary--pending-actions nil)
        (message "Tars: %s"
                 (mapconcat #'identity (nreverse results) " · "))
        (my/secretary-open)
        (when (and my/secretary--last-event-time
                   (fboundp 'my/cal-open)
                   (fboundp 'my/cal--week-start)
                   (y-or-n-p "Open calendar on that event's week? "))
          (setq my/cal-week-start
                (my/cal--week-start my/secretary--last-event-time))
          (my/cal-open))))))

(defun my/secretary-dismiss-pending ()
  (interactive)
  (setq my/secretary--pending-actions nil)
  (message "Dismissed proposed actions")
  (my/secretary-open))

;; ---------------------------------------------------------------------
;; Chat flow
;; ---------------------------------------------------------------------

(defun my/secretary--push (role text)
  (setq my/secretary--history
        (append my/secretary--history (list (cons role text)))))

(defun my/secretary--handle-reply (reply err &optional silent)
  "Process Gemini REPLY or ERR after a user message.
SILENT is threaded through from the initiating call (a closure
capture, not a dynamic binding -- this runs from an async process
sentinel, well after any `let' the caller might have used has already
unwound) so a dashboard-inline ask doesn't yank focus into the desk."
  (condition-case e
      (cond
       (err
        (my/secretary--push 'model (format "[error] %s" err))
        (my/secretary--refresh silent))
       ((or (null reply) (string-empty-p (string-trim reply)))
        (my/secretary--push 'model "(no response)")
        (my/secretary--refresh silent))
       (t
        (let* ((split (my/secretary--split-actions reply))
               (say (car split))
               (acts (cdr split)))
          (my/secretary--push 'model (if (string-empty-p say) reply say))
          (setq my/secretary--pending-actions acts)
          (my/secretary--refresh silent)
          (cond
           ((and acts my/secretary-auto-apply)
            (my/secretary-apply-pending t))
           (acts
            (when (y-or-n-p
                   (format "Tars proposed %d change(s). Apply now? "
                           (length acts)))
              (my/secretary-apply-pending t)))))))
    (error
     (my/secretary--push
      'model (format "[error handling reply] %s" (error-message-string e)))
     (setq my/secretary--status "error")
     (my/secretary--refresh silent))))

(defun my/secretary-send (text &optional silent)
  "Send TEXT to the secretary.
With SILENT non-nil (a dashboard-inline ask), rebuild buffers in place
without switching to the desk."
  (interactive (list (read-string "You: ")))
  (let ((text (string-trim (or text ""))))
    (when (string-empty-p text)
      (user-error "Empty message"))
    (my/secretary--push 'user text)
    (my/secretary--refresh silent)
    (my/secretary--call-llm
     (lambda (reply err)
       (run-at-time 0 nil #'my/secretary--handle-reply reply err silent)))))

(defun my/secretary-greet (&optional silent)
  "Start or restart conversation with a context-aware greeting."
  (interactive)
  (setq my/secretary--history nil
        my/secretary--pending-actions nil)
  (my/secretary--push
   'user
   "Please greet me for this session. Use my live context. Keep it short.")
  (my/secretary--refresh silent)
  (my/secretary--call-llm
   (lambda (reply err)
     ;; Drop the synthetic user turn from display? Keep for model continuity.
     (if err
         (my/secretary--push 'model (format "[error] %s" err))
       (let* ((split (my/secretary--split-actions (or reply "")))
              (say (car split)))
         (my/secretary--push 'model (if (string-empty-p say) (or reply "") say))
         (setq my/secretary--pending-actions (cdr split))))
     (run-at-time 0 nil #'my/secretary--refresh silent))))

(defun my/secretary-note ()
  "Add a free-form note to session context (what I'm working on, etc.)."
  (interactive)
  (let ((n (read-string "Note for Tars (session memory): ")))
    (when (not (string-empty-p (string-trim n)))
      (setq my/secretary--notes
            (if my/secretary--notes
                (concat my/secretary--notes "\n- " (string-trim n))
              (concat "- " (string-trim n))))
      (message "Noted.")
      (my/secretary-open))))

(defun my/secretary-clear ()
  (interactive)
  (when (y-or-n-p "Clear Tars chat history? ")
    (setq my/secretary--history nil
          my/secretary--pending-actions nil
          my/secretary--notes nil
          my/secretary--status "idle")
    (my/secretary-open)))

;; ---------------------------------------------------------------------
;; UI
;; ---------------------------------------------------------------------

(defun my/secretary--compute-width ()
  (setq my/secretary--width
        (max 60 (min 100 (- (window-body-width) 2)))))

(defun my/secretary--insert-header ()
  (let ((key (my/secretary--api-key)))
    (insert (propertize "Tars"
                        'face 'my/secretary-header)
            (propertize
             (format "  ·  %s  ·  %s"
                     my/secretary-model
                     my/secretary--status)
             'face 'my/secretary-muted)
            "\n")
    (insert (propertize
             (format "  API %s  ·  tasks → %s"
                     (if key
                         (format "ready · %s" my/secretary-provider)
                       (pcase my/secretary-provider
                         ('xai "missing XAI_API_KEY")
                         (_ "missing GEMINI_API_KEY")))
                     (file-name-nondirectory (my/secretary--todo-file)))
             'face (if key 'my/secretary-muted 'my/secretary-warn))
            "\n")
    (when my/secretary--notes
      (insert (propertize "  notes: " 'face 'my/secretary-muted)
              (propertize
               (truncate-string-to-width
                (replace-regexp-in-string "\n" " · " my/secretary--notes)
                (max 20 (- my/secretary--width 12)) 0 nil t)
               'face 'my/secretary-muted)
              "\n"))
    (insert (propertize
             "  RET ask  ·  y apply actions  ·  n dismiss  ·  N note  ·  G greet  ·  c clear  ·  q quit"
             'face 'my/secretary-muted)
            "\n\n")))

(defun my/secretary--insert-transcript ()
  (if (null my/secretary--history)
      (insert (propertize
               "  Press G to start (greeting), or RET to ask something.\n"
               'face 'my/secretary-muted)
              (propertize
               "  Examples:\n"
               'face 'my/secretary-muted)
              (propertize
               "    \"I have a meeting with Stan Friday 2–3pm about the QF club\"\n"
               'face 'my/secretary-muted)
              (propertize
               "    \"Add a TODO to finish the problem set by Thursday\"\n"
               'face 'my/secretary-muted)
              (propertize
               "    \"What's on my plate this week?\"\n"
               'face 'my/secretary-muted))
    (dolist (turn my/secretary--history)
      (let ((role (car turn))
            (text (cdr turn)))
        ;; Hide synthetic bootstrap user line if it's the greet seed
        (unless (and (eq role 'user)
                     (string-prefix-p "Please greet me for this session" text))
          (insert (propertize
                   (if (eq role 'user) "  You  " "  Tars ")
                   'face (if (eq role 'user)
                             'my/secretary-user
                           'my/secretary-bot)))
          (let ((fill-column (max 40 (- my/secretary--width 8)))
                (start (point)))
            (insert text)
            (fill-region start (point)))
          (insert "\n\n"))))))

(defun my/secretary--insert-pending ()
  (when my/secretary--pending-actions
    (insert (propertize
             (concat (make-string 4 ?─) "  proposed actions  "
                     (make-string 4 ?─))
             'face 'my/secretary-action)
            "\n")
    (let ((i 1))
      (dolist (act my/secretary--pending-actions)
        (let ((type (alist-get 'type act))
              (title (alist-get 'title act)))
          (insert (propertize
                   (format "  %d. [%s] %s"
                           i type (or title "?"))
                   'face 'my/secretary-action))
          (pcase type
            ((or "todo" "TODO")
             (when (alist-get 'scheduled act)
               (insert (propertize
                        (format "  sched %s" (alist-get 'scheduled act))
                        'face 'my/secretary-muted))))
            ((or "event" "EVENT" "calendar")
             (insert (propertize
                      (format "  %s %s%s"
                              (or (alist-get 'date act) "")
                              (or (alist-get 'start act) "")
                              (if (alist-get 'end act)
                                  (format "–%s" (alist-get 'end act))
                                ""))
                      'face 'my/secretary-muted))))
          (insert "\n")
          (setq i (1+ i)))))
    (insert (propertize "  Press y to create these in org, n to dismiss.\n"
                        'face 'my/secretary-muted)
            "\n")))

(defun my/secretary--build ()
  "Render current state into the secretary buffer, without selecting it."
  (let ((buf (get-buffer-create my/secretary-buffer-name))
        (win (or (get-buffer-window my/secretary-buffer-name)
                 (selected-window))))
    (with-selected-window win
      (with-current-buffer buf
        (let ((inhibit-read-only t)
              (pos (point)))
          (my/secretary--compute-width)
          (erase-buffer)
          (my/secretary--insert-header)
          (my/secretary--insert-transcript)
          (my/secretary--insert-pending)
          (my/secretary-mode)
          (goto-char (min pos (point-max))))))))

(defun my/secretary-open ()
  "Open the Tars desk, switching to it."
  (interactive)
  (my/secretary--build)
  (switch-to-buffer (get-buffer-create my/secretary-buffer-name)))

(defun my/secretary--maybe-refresh-dashboard ()
  "Rebuild the dashboard, only if it's currently on screen, so its
Tars card picks up the latest status/reply without a manual
refresh -- mirrors the weather module's identical dashboard poke."
  (when (and (fboundp 'my/dash-open)
             (boundp 'my/dash-buffer-name)
             (get-buffer-window my/dash-buffer-name))
    (my/dash-open)))

(defun my/secretary--refresh (&optional silent)
  "Rebuild the secretary buffer in place; switch to it unless SILENT.
Used instead of `my/secretary-open' by the async reply/greet paths so
a dashboard-inline ask (SILENT) doesn't steal focus into the desk."
  (my/secretary--build)
  (unless silent (switch-to-buffer (get-buffer-create my/secretary-buffer-name)))
  (my/secretary--maybe-refresh-dashboard))

(defun my/secretary-status-line ()
  "One-line status for the dashboard's Tars card: no transcript,
just the latest thing it said (or what's blocking it)."
  (cond
   ((not (my/secretary--api-key))
    (pcase my/secretary-provider
      ('xai "Set XAI_API_KEY (console.x.ai) to enable.")
      (_ "Set GEMINI_API_KEY to enable.")))
   ((string= my/secretary--status "thinking…") "Thinking…")
   (my/secretary--pending-actions
    (format "%d action(s) awaiting approval — open to review."
            (length my/secretary--pending-actions)))
   (my/secretary--history
    (let ((last-model (seq-find (lambda (turn) (eq (car turn) 'model))
                                 (reverse my/secretary--history))))
      (if last-model
          (car (split-string (string-trim (cdr last-model)) "\n" t))
        "…")))
   (t "Press a to ask, or wait for your morning greeting.")))

(define-derived-mode my/secretary-mode special-mode "Tars"
  "Conversational secretary (Tars)."
  (setq buffer-read-only t
        truncate-lines nil)
  (display-line-numbers-mode -1)
  (when (fboundp 'evil-define-key)
    (evil-define-key '(normal motion) my/secretary-mode-map
      (kbd "RET") #'my/secretary-send
      (kbd "i") #'my/secretary-send
      (kbd "y") #'my/secretary-apply-pending
      (kbd "Y") #'my/secretary-apply-pending
      (kbd "n") #'my/secretary-dismiss-pending
      (kbd "N") #'my/secretary-note
      (kbd "G") #'my/secretary-greet
      (kbd "c") #'my/secretary-clear
      (kbd "g") #'my/secretary-open
      (kbd "r") #'my/secretary-open
      (kbd "q") #'quit-window)))

(when (fboundp 'evil-define-key)
  (evil-define-key 'normal 'global (kbd "<leader>o s") #'my/secretary-open))

(provide 'init-secretary)
;;; init-secretary.el ends here
