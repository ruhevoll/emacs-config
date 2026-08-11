;;; init.el --- Emacs configuration entry point -*- lexical-binding: t; -*-

;;; Commentary:
;; Thin loader. All actual configuration lives in modular files under
;; lisp/, one per concern (init-org.el, init-evil.el, init-latex.el, ...).
;; Frame chrome that doesn't need packages lives in early-init.el instead.

;;; Code:

(setq custom-file (locate-user-emacs-file "custom.el"))
(when (file-exists-p custom-file)
  (load custom-file))

;; Machine-local secrets (API keys). Gitignored — never commit.
(let ((secrets (locate-user-emacs-file "local-secrets.el")))
  (when (file-readable-p secrets)
    (load secrets nil t)))

;; Identity — read by mail/citar/Tars at their own load time, so this
;; has to come before the module `dolist' below.
(setq user-full-name "Jacob White")

(add-to-list 'load-path (locate-user-emacs-file "lisp"))

(dolist (module '(init-packages
                   init-ui
                   init-evil
                   init-completion
                   init-navigation
                   init-projects
                   init-git
                   init-workspace
                   init-org
                   init-org-mathjax
                   init-org-roam
                   init-agenda
                   init-calendar
                   init-weather
                   init-radar
                   init-nowplaying
                   init-2048
                   init-mail
                   init-news
                   init-secretary
                   init-tutor
                   init-learning
                   init-citar
                   init-journal
                   init-drill
                   init-treesit
                   init-prog
                   init-python
                   init-cpp
                   init-rust
                   init-debug
                   init-terminal
                   init-latex
                   init-pdf
                   init-dashboard
                   init-notes-desk
                   init-dev-desk
                   init-keys))
  (require module))

;;; init.el ends here
