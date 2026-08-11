;;; init-completion.el --- In-buffer completion, LSP, actions -*- lexical-binding: t; -*-
;;; Code:

(use-package corfu
  :init (global-corfu-mode)
  :custom (corfu-auto t) (corfu-cycle t))

(use-package eglot
  :hook ((c-ts-mode c++-ts-mode python-ts-mode rust-ts-mode) . eglot-ensure)
  :config (setq eglot-events-buffer-size 0))

(use-package embark
  :bind
  (("C-." . embark-act)
   ("C-;" . embark-dwim)
   ("C-h B" . embark-bindings))
  :init
  (setq prefix-help-command #'embark-prefix-help-command))

(provide 'init-completion)
;;; init-completion.el ends here
