;;; init-evil.el --- Evil mode and integration -*- lexical-binding: t; -*-
;;; Code:

(use-package evil
  :init
  (setq evil-want-integration t
        evil-want-keybinding nil)
  :config
  (evil-mode 1)
  (define-key evil-motion-state-map (kbd "C-.") nil)
  (evil-set-leader 'normal (kbd "SPC")))

(use-package evil-collection
  :after evil
  :config
  (evil-collection-init))

(provide 'init-evil)
;;; init-evil.el ends here
