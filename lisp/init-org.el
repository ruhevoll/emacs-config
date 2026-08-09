;;; init-org.el --- Core Org mode configuration -*- lexical-binding: t; -*-
;;; Code:

(use-package org
  :config
  (setq org-directory "~/Org"
        org-default-notes-file (concat org-directory "/inbox.org")
        ;; `org-agenda-files' only expands one level of a directory entry
        ;; (not recursive), so course material grouped under courses/
        ;; (crypto.org, school.org -- both carry SCHEDULED entries) needs
        ;; its own explicit entry or it silently drops out of the agenda
        ;; and the dashboard's Tasks card.
        org-agenda-files (list org-directory
                                (expand-file-name "courses" org-directory))
        org-startup-indented t
        org-hide-emphasis-markers t
        org-ellipsis " ▾"
        ;; Org's own default (confirmed: `org-startup-truncated' is `t'
        ;; out of the box) truncates long lines instead of wrapping them
        ;; -- fine for tables/agendas, bad for prose notes and the Tutor
        ;; transcript (both just run off the right edge). `visual-line-mode'
        ;; below wraps at word boundaries instead of the plain mid-word
        ;; wrap `truncate-lines nil' alone would give.
        org-startup-truncated nil
        org-todo-keywords
        '((sequence "TODO(t)" "NEXT(n)" "WAITING(w@/!)" "|" "DONE(d!)" "CANCELLED(c@)"))
        org-todo-keyword-faces
        '(("NEXT" . org-todo-next)
          ("WAITING" . org-todo-waiting)
          ("CANCELLED" . (:inherit org-done :strike-through t)))
        org-log-done 'time
        org-log-into-drawer t
        ;; `org-preview-latex-default-process' is set in
        ;; init-org-mathjax.el (the module that actually owns it now).
        ;;
        ;; Persistent, not PID-scoped: org's own cache filename is a
        ;; SHA1 of the LaTeX content + the full `org-format-latex-options'
        ;; plist (including `:scale') + resolved colors -- confirmed by
        ;; reading `org-format-latex' directly, not assumed -- so it's
        ;; already self-invalidating on any real change. PID-scoping
        ;; (wiping the whole cache every session) was a fix for when
        ;; `:scale' was a hardcoded constant and a stale-DPI image could
        ;; wrongly look valid; now that `my/org-latex-preview-scale'
        ;; below computes it live from `frame-char-height'/display DPI
        ;; every time, the hash already can't go stale, so wiping
        ;; everything every session no longer protects against anything
        ;; real -- it only throws away free instant-reload for notes
        ;; that haven't changed.
        org-preview-latex-image-directory
        (expand-file-name "emacs-org-latex-preview/"
                           (or (getenv "XDG_CACHE_HOME")
                               (expand-file-name ".cache" (getenv "HOME")))))

  (setq org-capture-templates
        `(("t" "Today's Task" entry (file+headline ,(concat org-directory "/todo.org") "Tasks")
           "* TODO %?\n  SCHEDULED: %t")))

  ;; ----------------------------------------------------------------
  ;; Graphviz (dot) diagrams -- structural causal models / DAGs, see
  ;; the `scm' snippet in snippets/org-mode/.
  ;; ----------------------------------------------------------------
  (org-babel-do-load-languages 'org-babel-load-languages '((dot . t)))

  ;; `dot' is a pure declarative graph-description language -- no
  ;; shell/file/network access of its own -- so it's safe to exempt
  ;; from org's normal "Really evaluate this code block?" prompt.
  ;; Every other babel language keeps the confirmation untouched.
  (setq org-confirm-babel-evaluate
        (lambda (lang _body) (not (string= lang "dot"))))

  ;; A note with a rendered graph in it should show the picture the
  ;; moment it's opened, not just after re-running the block by hand.
  (setq org-startup-with-inline-images t)
  ;; ... and re-running the block (C-c C-c) should refresh the picture
  ;; immediately too, not require a separate manual redisplay step.
  (add-hook 'org-babel-after-execute-hook #'org-display-inline-images))

(use-package org-modern
  :after org
  :config
  (global-org-modern-mode))

(use-package org-fragtog
  :hook (org-mode . org-fragtog-mode))

(use-package org-appear
  :after org
  :hook (org-mode . org-appear-mode)
  :custom
  (org-appear-autolinks t)
  (org-appear-autosubmarkers t)
  (org-appear-autoentities t))

(use-package evil-org
  :after (evil org)
  :hook (org-mode . evil-org-mode)
  :config
  (require 'evil-org-agenda)
  (evil-org-agenda-set-keys))

;; ======================================================
;; LaTeX fragment preview: auto-scale + reliable caching
;; ======================================================
;;
;; Three real bugs used to cause "the math is a different size than the
;; text, and looks different every time I reopen the file":
;;
;; 1. Org's on-disk preview cache is keyed by a hash of the LaTeX
;;    content + `org-format-latex-options' + resolved colors -- but NOT
;;    by the display's actual DPI, even though the rendered pixel size
;;    (`org-create-formula-image') is `scale * display-dpi'. Reopen the
;;    same file on a different monitor (or a fresh daemon frame) and a
;;    stale image with the *old* DPI baked in gets silently reused,
;;    since its hash still matches. Scoping the cache directory to this
;;    Emacs process's PID (above) means every session starts from an
;;    empty cache, so previews always regenerate against the DPI that's
;;    actually in effect right now. Caching within a session is
;;    untouched, so re-visiting a buffer is still instant.
;;
;; 2. The old setup tracked zoom in one global `defvar' shared by every
;;    org buffer, while `text-scale-increase' is buffer-local -- so
;;    zooming in one note bled its scale into every other note's
;;    previews. Scale is now derived live from the current buffer's own
;;    `text-scale-mode-amount', so it's always correct for that buffer
;;    and never carries state between sessions.
;;
;; 3. The scale used to be a flat magic number (`1.6') tuned by eye once
;;    for whatever font/size/monitor happened to be active that day --
;;    with no relationship to the buffer's actual font, so it silently
;;    goes stale the moment the font, its size, or the display DPI ever
;;    changes (confirmed this is exactly what happened -- previews
;;    reading as "awkwardly big next to the font"). Org's own :scale
;;    has nothing to do with Emacs's font size either: per
;;    `org-create-formula-image', at :scale 1.0 the preview renders
;;    LaTeX's \normalsize (10pt -- `org-format-latex-header' uses
;;    `\documentclass{article}' with no size option, which defaults to
;;    10pt) at (DPI / 72.27) pixels, using only the *physical* display
;;    DPI (`org--get-display-dpi') -- Emacs's chosen font height never
;;    enters that calculation at all. `my/org-latex-preview-scale' below
;;    now solves for the :scale that instead makes that reference
;;    10pt character exactly `frame-char-height' pixels tall -- i.e.
;;    proportional to whatever font this buffer is actually using right
;;    now -- so it tracks a font/size/monitor change automatically
;;    instead of needing to be re-tuned by hand again.

(defcustom my/org-latex-preview-char-ratio 1.0
  "Target LaTeX preview height, as a multiple of this buffer's actual
font line-height (`frame-char-height'). 1.0 sizes a plain inline
fragment to about one line, matching the surrounding text; taller
constructs (fractions, matrices, ...) still render taller than that in
absolute terms, same as real typeset math -- this only controls the
common baseline, not a uniform image size."
  :type 'number
  :group 'org-latex)

(defun my/org-latex-preview-scale ()
  "Current LaTeX preview :scale, proportional to this buffer's actual
font size and the display's physical DPI (see the comment block
above) rather than a fixed guess, so it stays correct automatically if
the font, its size, or the monitor ever changes. Falls back to a
plain 1.0 when no graphic display is available yet (e.g. a daemon
frame that hasn't been created, or batch-mode testing) since
`org--get-display-dpi' hard-errors otherwise -- previews aren't
actually generated in that situation regardless, so the fallback value
itself is inert, just needs to not error."
  (* (if (display-graphic-p)
         (let* ((dpi (org--get-display-dpi))
                (reference-char-px (/ (* 10.0 dpi) 72.27))
                (target-px (* my/org-latex-preview-char-ratio (frame-char-height))))
           (/ target-px reference-char-px))
       1.0)
     (expt text-scale-mode-step text-scale-mode-amount)))

(defun my/org-refresh-latex-scale ()
  "Recompute and reapply this buffer's LaTeX preview scale."
  (when (derived-mode-p 'org-mode)
    (setq-local org-format-latex-options
                (plist-put (copy-sequence org-format-latex-options)
                           :scale (my/org-latex-preview-scale)))
    (org-clear-latex-preview (point-min) (point-max))
    (org-latex-preview '(16))))

;; Zoom with Emacs's own text-scale keys; the hook below keeps previews
;; in sync automatically, so no bespoke regeneration call is needed here.
(add-hook 'text-scale-mode-hook #'my/org-refresh-latex-scale)
(add-hook 'org-mode-hook #'my/org-refresh-latex-scale)

;; Word-boundary wrapping for every org buffer, including the Tutor
;; transcript (`*Tutor*' is `org-mode' too -- see init-tutor.el -- so
;; this one hook covers both without a separate fix there).
(add-hook 'org-mode-hook #'visual-line-mode)

(defun my/org-zoom-in ()
  (interactive)
  (text-scale-increase 1))

(defun my/org-zoom-out ()
  (interactive)
  (text-scale-decrease 1))

(defun my/org-zoom-reset ()
  (interactive)
  (text-scale-set 0))

(evil-define-key 'normal 'org-mode-map
  (kbd "<leader>z +") #'my/org-zoom-in
  (kbd "<leader>z -") #'my/org-zoom-out
  (kbd "<leader>z 0") #'my/org-zoom-reset)

(defun my/force-refresh-latex ()
  "Force regenerate all LaTeX previews in the entire buffer.
`org-latex-preview' skips fragments that already have an overlay, so a
true refresh needs an explicit clear (arg 64) before a re-preview
(arg 16) -- calling 64 alone (the old behavior here) only ever cleared
previews and never redrew them."
  (interactive)
  (when (derived-mode-p 'org-mode)
    (message "Regenerating all LaTeX previews...")
    (org-latex-preview '(64))
    (org-latex-preview '(16))
    (message "LaTeX previews refreshed.")))

(defun my/org-refresh-latex-after-edit (&rest _)
  "Refresh LaTeX previews in the current buffer after structural edits."
  (when (derived-mode-p 'org-mode)
    (org-latex-preview '(16))))

(advice-add 'org-insert-item :after #'my/org-refresh-latex-after-edit)

;; In daemon mode, buffers can be visited before the first real client
;; frame (and its real font/DPI) exists. Re-sync previews once a frame
;; actually shows up so they never lock in whatever a frame-less
;; default guessed.
(when (daemonp)
  (add-hook 'server-after-make-frame-hook
            (lambda ()
              (dolist (buf (buffer-list))
                (with-current-buffer buf
                  (my/org-refresh-latex-scale))))))

(provide 'init-org)
;;; init-org.el ends here
