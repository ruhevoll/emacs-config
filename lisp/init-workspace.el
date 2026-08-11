;;; init-workspace.el --- File tree, outline, per-project workspaces, panels -*- lexical-binding: t; -*-

;;; Commentary:
;; Four independent navigation aids, all leader-bound in init-keys.el
;; (global, not mode-local -- same precedent as project/buffer/git
;; bindings there):
;;
;; - treemacs: project file tree (`SPC p t'), themed with nerd-icons
;;   (matches nerd-icons already used elsewhere instead of treemacs's
;;   own icon set) and `treemacs-git-mode' for git-status coloring --
;;   that's a built-in treemacs feature, not a separate package.
;; - imenu-list: current-buffer symbol outline sidebar (`SPC b o').
;; - perspective.el: one buffer-list/workspace per project, so
;;   `consult-buffer' (init-navigation.el) doesn't fill up with every
;;   other project's buffers -- wired to fire automatically on
;;   `projectile-switch-project'.
;; - popper: corrals compilation/flymake/help/vterm buffers into a
;;   toggleable bottom panel instead of splitting the window layout
;;   every time one pops up.
;;
;; ace-window (`M-o', not leader -- same precedent as `avy' getting a
;; direct key in init-projects.el) is the window-level analog of avy's
;; in-buffer jump.

;;; Code:

(use-package treemacs
  :commands (treemacs treemacs-select-window)
  :config
  (setq treemacs-git-mode 'deferred))

(use-package treemacs-nerd-icons
  :after treemacs
  :config
  (treemacs-load-theme "nerd-icons"))

(use-package treemacs-projectile :after (treemacs projectile))
(use-package treemacs-evil :after (treemacs evil))

(use-package imenu-list
  :commands imenu-list-smart-toggle
  :custom
  (imenu-list-focus-after-activation t)
  (imenu-list-auto-resize nil))

(use-package perspective
  :init
  ;; All perspective commands are bound under our own leader (`SPC w'),
  ;; not persp-mode's own prefix map, so there's no prefix key to set --
  ;; suppress the startup warning that otherwise nags about it.
  (setq persp-suppress-no-prefix-key-warning t)
  (persp-mode)
  :config
  (defun my/persp-switch-on-projectile-switch ()
    "Switch to (or create) a perspective named after the project root.
Runs on `projectile-after-switch-project-hook' so each project keeps
its own buffer list instead of piling into one shared list -- this is
what actually makes `consult-buffer' feel scoped per-project."
    (when-let ((root (projectile-project-root)))
      (persp-switch (directory-file-name root))))
  (add-hook 'projectile-after-switch-project-hook #'my/persp-switch-on-projectile-switch))

(use-package popper
  :init
  (setq popper-reference-buffers
        '("\\*compilation\\*"
          "\\*Flymake diagnostics.*\\*"
          "\\*eldoc\\*"
          "\\*Warnings\\*"
          "\\*vterm\\*"
          "\\*agent:.*\\*"
          help-mode
          compilation-mode))
  (popper-mode +1)
  (popper-echo-mode +1))

(use-package ace-window
  :bind ("M-o" . ace-window))

(provide 'init-workspace)
;;; init-workspace.el ends here
