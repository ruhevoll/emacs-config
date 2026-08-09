;;; init-prog.el --- Shared eglot editing UX -*- lexical-binding: t; -*-

;;; Commentary:
;; One `<leader> l' ("language tooling") menu for every eglot-managed
;; buffer (Python, C++ today), bound on `eglot-mode-map' -- the public
;; keymap eglot's own manual documents for exactly this purpose
;; (`eglot--managed-mode', the internal minor mode that turns on when
;; eglot actually attaches to a buffer, uses it as its `:keymap', so
;; bindings here only activate in buffers eglot is managing -- never in
;; a plain-text buffer that merely happens to be in `python-mode').
;;
;; LaTeX gets its own, differently-populated `<leader> l' menu, scoped
;; to `LaTeX-mode-map' instead -- see init-latex.el. Same prefix letter
;; reused on purpose, no collision: major modes are mutually exclusive,
;; same precedent as reusing `<leader>z' for org's vs. LaTeX's own
;; preview-zoom bindings.
;;
;; Go-to-definition/references (`M-.'/`M-,', xref) already work out of
;; the box once eglot attaches -- nothing to add for those here.

;;; Code:

(require 'eglot)

(defun my/prog-format-buffer ()
  "Format the current buffer with this language's own formatter.
Dispatches by major mode to `my/python-format-buffer'/
`my/cpp-format-buffer' (defined in their own language modules) so the
manual keybinding and format-on-save share one codepath, rather than
also wiring eglot's own LSP-formatting request as a second, possibly
divergent path."
  (interactive)
  (cond
   ((derived-mode-p 'python-mode) (my/python-format-buffer))
   ((derived-mode-p 'c-mode 'c++-mode) (my/cpp-format-buffer))
   (t (message "No formatter wired up for %s" major-mode))))

(evil-define-key '(normal motion) eglot-mode-map
  (kbd "<leader>l r") #'eglot-rename
  (kbd "<leader>l a") #'eglot-code-actions
  (kbd "<leader>l f") #'my/prog-format-buffer
  (kbd "<leader>l d") #'eldoc-doc-buffer)

(provide 'init-prog)
;;; init-prog.el ends here
