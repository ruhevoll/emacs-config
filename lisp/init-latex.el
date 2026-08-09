;;; init-latex.el --- AUCTeX, YASnippet, LaTeX editing -*- lexical-binding: t; -*-
;;; Code:

(use-package yasnippet
  :config
  (setq yas-snippet-dirs '("~/.emacs.d/snippets"))
  (setq yas-triggers-in-field t)
  (yas-global-mode 1)

  ;; Fixes "$ff<TAB>" (a trigger typed right after an opening LaTeX `$',
  ;; no space) not expanding in org-mode. Root cause, confirmed via
  ;; `char-syntax': org-mode's syntax table classifies `$' as
  ;; word-constituent ("w"), unlike AUCTeX's `LaTeX-mode' (correctly
  ;; "$", a delimiter class). Every entry in the default
  ;; `yas-key-syntaxes' either skips backward by that same "w"/"w_"
  ;; class or, for `yas-try-key-from-whitespace', by everything up to
  ;; whitespace -- so in org-mode all of them walk straight through the
  ;; `$' and try to match the whole "$ff" as the trigger, which isn't a
  ;; registered key, and expansion silently fails (LaTeX-mode is
  ;; unaffected: its later syntax-class attempts already stop at `$'
  ;; correctly). Prepending a matcher that also stops at a literal `$'
  ;; fixes org-mode and is a no-op everywhere `$' isn't adjacent to a
  ;; trigger, so this is safe to set globally rather than scoping it.
  (defun my/yas-try-key-stop-at-dollar (_start-point)
    "As a `yas-key-syntaxes' element: like `yas-try-key-from-whitespace'
but also stops at a preceding `$'."
    (skip-chars-backward "^$[:space:]\n"))

  (add-to-list 'yas-key-syntaxes #'my/yas-try-key-stop-at-dollar))

(use-package yasnippet-snippets :after yasnippet)

;; The `snippets/latex-mode/' table is written for math, not the literal
;; `latex-mode' major mode -- AUCTeX's `LaTeX-mode' already pulls it in
;; for free (yasnippet activates a table for the buffer's exact
;; major-mode symbol, and `LaTeX-mode' happens to resolve to it), but
;; `org-mode' does not, since org isn't derived from (or named) either
;; LaTeX mode. Without this, org buffers get zero snippet tables at all
;; -- confirmed via `yas--get-snippet-tables' in a fresh org buffer --
;; so the same math snippets used in course notes' inline LaTeX silently
;; never worked there.
(add-hook 'org-mode-hook (lambda () (yas-activate-extra-mode 'latex-mode)))

(defun my/org-yas-tab ()
  "Jump to the next snippet field, expand a trigger, or cycle org visibility.
Mirrors `my/latex-yas-tab' below -- org's own TAB (`org-cycle') is the
right fallback here instead of indentation, but the underlying problem
is identical: `org-mode-map' binds TAB straight to `org-cycle' (see
org-keys.el), so plain `yas-minor-mode' being on is not enough --
confirmed TAB in org insert-state resolved to bare `org-cycle', never
reaching yasnippet, before this override existed."
  (interactive)
  (cond
   ((yas-active-snippets)
    (yas-next-field-or-maybe-expand))
   ((let ((yas-fallback-behavior 'return-nil))
      (yas-expand))
    nil)
   (t
    (org-cycle))))

(evil-define-key 'insert org-mode-map (kbd "TAB") 'my/org-yas-tab)
(evil-define-key 'insert org-mode-map (kbd "<tab>") 'my/org-yas-tab)

(use-package tex
  :ensure auctex
  :hook ((LaTeX-mode . turn-on-reftex)
         (LaTeX-mode . TeX-source-correlate-mode)
         (LaTeX-mode . TeX-fold-mode)
         (LaTeX-mode . yas-minor-mode)
         (LaTeX-mode . my/latex-enable-compile-on-save))
  :config
  (setq-default TeX-PDF-mode t)
  (setq TeX-view-program-selection '((output-pdf "PDF Tools"))
        TeX-source-correlate-start-server t
        TeX-auto-save t
        TeX-parse-self t
        TeX-save-query nil)

  (defun my/latex-yas-tab ()
    "Jump to the next snippet field, expand a trigger, or indent."
    (interactive)
    (cond
     ((yas-active-snippets)
      (yas-next-field-or-maybe-expand))
     ((let ((yas-fallback-behavior 'return-nil))
        (yas-expand))
      nil)
     (t
      (indent-for-tab-command))))

  (evil-define-key 'insert LaTeX-mode-map (kbd "TAB") 'my/latex-yas-tab)
  (evil-define-key 'insert LaTeX-mode-map (kbd "<tab>") 'my/latex-yas-tab)

  ;; `<leader>l' ("language tooling") menu, scoped to `LaTeX-mode-map' --
  ;; same prefix letter as the eglot menu in init-prog.el for
  ;; Python/C++, no collision since major modes are mutually exclusive
  ;; (same precedent as reusing `<leader>z' for org's vs. LaTeX's own
  ;; preview-zoom bindings in init-org.el).
  ;; `require'd explicitly rather than relying on autoloads: neither
  ;; function carries an autoload cookie in this AUCTeX build, so
  ;; binding them without this would bind to an undefined command until
  ;; something else happened to load `preview' first.
  (require 'preview)
  (evil-define-key '(normal motion) LaTeX-mode-map
    (kbd "<leader>l p") #'preview-at-point
    (kbd "<leader>l b") #'preview-buffer
    (kbd "<leader>l c") #'TeX-command-master
    (kbd "<leader>l v") #'TeX-view
    (kbd "<leader>l k") (lambda () (interactive) (TeX-command "ChkTeX" #'TeX-master-file)))

  (defun my/latex-compile-on-save ()
    "Recompile the document with the default TeX command (LatexMk)."
    (let ((TeX-save-query nil))
      (TeX-command TeX-command-default #'TeX-master-file -1)))

  (defun my/latex-enable-compile-on-save ()
    "Wire `my/latex-compile-on-save' to run after every save, this buffer only."
    (add-hook 'after-save-hook #'my/latex-compile-on-save nil t)))

;; This is what `TeX-command-default "LatexMk"' was always meant to
;; point at: this package is what registers a "LatexMk" entry in
;; `TeX-command-list' in the first place. It was never actually
;; installed/wired up before, so the default command pointed at
;; nothing and every save/compile silently had no effect.
(use-package auctex-latexmk
  :after tex
  :config
  (auctex-latexmk-setup)
  (setq auctex-latexmk-inherit-TeX-PDF-mode t)
  (setq TeX-command-default "LatexMk"))

(provide 'init-latex)
;;; init-latex.el ends here
