;;; init-git.el --- Git and GitHub: magit, forge, inline diff/blame -*- lexical-binding: t; -*-

;;; Commentary:
;; magit moved here from init-projects.el -- this file is git/GitHub as
;; its own concern, not bundled with project/file navigation.
;;
;; `forge' (:after magit) adds GitHub PRs/issues/checks as sections
;; inside `magit-status' and a `forge-dispatch' transient, the same way
;; `magit-dispatch' already works -- no separate UI to learn. It needs a
;; GitHub personal access token in `~/.authinfo' (or `~/.authinfo.gpg'),
;; e.g. `machine api.github.com login <username>^forge password <token>'.
;; That's a credential, so it's a manual step outside this config, not
;; something wired up here -- forge degrades gracefully without it
;; (magit-status just won't show PR/issue sections yet).
;;
;; `diff-hl' is the inline fringe gutter (added/changed/deleted lines)
;; while editing -- `global-diff-hl-mode' turns it on everywhere,
;; `diff-hl-flydiff-mode' updates it live as you type rather than only
;; on save, `diff-hl-dired-mode' extends the same coloring into dired
;; (and, via its dired backend, into treemacs -- see init-workspace.el).
;;
;; `blamer' is GitLens-style inline blame -- who/when changed this line,
;; as ghost text at end of line. Left off by default (`:commands', not
;; `:init') since it's visually noisy in dense code; toggled per-buffer
;; with `SPC g b' (init-keys.el).

;;; Code:

(use-package magit :commands magit-status)

(use-package forge :after magit)

(use-package diff-hl
  :init
  (global-diff-hl-mode)
  (diff-hl-flydiff-mode)
  :hook (dired-mode . diff-hl-dired-mode))

(use-package blamer
  :commands blamer-mode
  :custom
  (blamer-idle-time 0.3)
  (blamer-min-offset 20))

(use-package browse-at-remote :commands browse-at-remote)

(provide 'init-git)
;;; init-git.el ends here
