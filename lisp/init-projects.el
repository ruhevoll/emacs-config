;;; init-projects.el --- Projects, navigation -*- lexical-binding: t; -*-
;;; Code:
;; Git itself (magit, forge, diff-hl, blamer, browse-at-remote) lives in
;; init-git.el, not here -- this file is project/file navigation only.

(use-package projectile
  :init (projectile-mode +1))

(use-package avy
  :bind (("C-:" . avy-goto-char)
         ("C-'" . avy-goto-char-2)))

(provide 'init-projects)
;;; init-projects.el ends here
