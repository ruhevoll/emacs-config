;;; init-projects.el --- Projects, git, navigation -*- lexical-binding: t; -*-
;;; Code:

(use-package projectile
  :init (projectile-mode +1))

(use-package magit :commands magit-status)

(use-package avy
  :bind (("C-:" . avy-goto-char)
         ("C-'" . avy-goto-char-2)))

(provide 'init-projects)
;;; init-projects.el ends here
