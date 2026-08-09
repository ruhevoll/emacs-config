;;; init-ui.el --- Theme, fonts, and editor chrome -*- lexical-binding: t; -*-
;;; Code:

(add-to-list 'custom-theme-load-path (locate-user-emacs-file "themes"))

;; Utility config (org face inheritance, visual bell) independent of which
;; theme is active; the actual color theme is one of our own, below.
(use-package doom-themes
  :config
  (setq doom-themes-enable-bold t
        doom-themes-enable-italic t)
  (doom-themes-visual-bell-config)
  (doom-themes-org-config))

(use-package all-the-icons)
(use-package nerd-icons)

(defvar my/anthropic-theme-variant 'dark
  "Which Anthropic theme variant is currently active, `dark' or `light'.")

(defun my/load-anthropic-theme (variant)
  "Load the Anthropic VARIANT theme (`dark' or `light'), disabling the other."
  (let ((theme (if (eq variant 'light) 'anthropic-light 'anthropic-dark)))
    (mapc #'disable-theme custom-enabled-themes)
    (load-theme theme t)
    (setq my/anthropic-theme-variant variant)))

(defun my/toggle-anthropic-theme ()
  "Toggle between the dark and light Anthropic theme variants."
  (interactive)
  (my/load-anthropic-theme (if (eq my/anthropic-theme-variant 'dark) 'light 'dark)))

(my/load-anthropic-theme 'dark)

(use-package doom-modeline
  :init (doom-modeline-mode 1)
  :custom
  (doom-modeline-height 28)
  (doom-modeline-icon t)
  (doom-modeline-buffer-file-name-style 'truncate-with-project))

(defun my/set-font-faces ()
  (set-face-attribute 'default nil :font "JetBrains Mono" :height 110 :weight 'medium)
  (set-face-attribute 'fixed-pitch nil :font "JetBrains Mono" :height 110 :weight 'medium)
  (set-face-attribute 'variable-pitch nil :font "Sans Serif" :height 120 :weight 'regular))

(if (daemonp)
    (add-hook 'server-after-make-frame-hook #'my/set-font-faces)
  (my/set-font-faces))

(setq display-line-numbers-type 'relative)
(global-display-line-numbers-mode 1)

(electric-pair-mode 1)

(global-auto-revert-mode 1)
(setq global-auto-revert-non-file-buffers t)
(setq global-auto-revert-ignore-modes nil)

(provide 'init-ui)
;;; init-ui.el ends here
