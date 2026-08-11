;;; init-treesit.el --- Tree-sitter major modes, structural editing aids -*- lexical-binding: t; -*-

;;; Commentary:
;; `major-mode-remap-alist' (Emacs 29+) is what actually switches
;; Python/C/C++ buffers to `python-ts-mode'/`c-ts-mode'/`c++-ts-mode' --
;; existing `auto-mode-alist' entries keep working unchanged since they
;; call the mode function by *name* (e.g. `python-mode') and remapping
;; intercepts at that point. Rust has no legacy mode to remap from, so
;; it gets a direct `auto-mode-alist' entry to `rust-ts-mode'.
;;
;; This is a *full switch*, not dual-wiring old and new mode symbols:
;; `python-ts-mode' etc. are separate major modes, not derived from
;; their non-ts counterparts, so every hook/keymap keyed on the old
;; symbol (init-completion.el's eglot hook, init-python.el's venv/format
;; hooks, init-cpp.el's format hook and `<leader>l g' binding) has to
;; move to the -ts-mode symbol or it silently stops firing. init-prog.el
;; is the one exception -- its `<leader>l' menu binds on `eglot-mode-map'
;; (the generic eglot minor-mode keymap), which attaches regardless of
;; the underlying major mode, so it needs no change.
;;
;; Grammars aren't bundled -- `my/treesit-install-grammars' compiles
;; them (needs a C compiler + git, both present on this machine). Run it
;; once, manually, interactively; can't be done silently from this file.

;;; Code:

(setq major-mode-remap-alist
      (append '((python-mode . python-ts-mode)
                (c-mode      . c-ts-mode)
                (c++-mode    . c++-ts-mode))
              major-mode-remap-alist))

(add-to-list 'auto-mode-alist '("\\.rs\\'" . rust-ts-mode))

(setq treesit-language-source-alist
      '((python . ("https://github.com/tree-sitter/tree-sitter-python"))
        (c      . ("https://github.com/tree-sitter/tree-sitter-c"))
        (cpp    . ("https://github.com/tree-sitter/tree-sitter-cpp"))
        (rust   . ("https://github.com/tree-sitter/tree-sitter-rust"))))

(defun my/treesit-install-grammars ()
  "Compile and install the tree-sitter grammars this config's major
modes need (python, c, cpp, rust). One-time setup -- run manually after
a fresh checkout; needs a C compiler and git on PATH."
  (interactive)
  (dolist (lang '(python c cpp rust))
    (treesit-install-language-grammar lang)))

(use-package rainbow-delimiters
  :hook (prog-mode . rainbow-delimiters-mode))

(use-package indent-bars
  :hook (prog-mode . indent-bars-mode)
  :custom
  (indent-bars-treesit-support t)
  (indent-bars-color '(font-lock-comment-face :face-fg t))
  (indent-bars-highlight-current-depth '(:face default :blend 0.4)))

(provide 'init-treesit)
;;; init-treesit.el ends here
