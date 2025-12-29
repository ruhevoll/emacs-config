;;; init.el --- The "Ultimate Workstation" (Restored)

;; ======================================================
;; 1. PACKAGE MANAGEMENT (Melpa)
;; ======================================================
(require 'package)
(add-to-list 'package-archives '("melpa" . "https://melpa.org/packages/") t)
(package-initialize)

(unless (package-installed-p 'use-package)
  (package-refresh-contents)
  (package-install 'use-package))
(require 'use-package)
(setq use-package-always-ensure t)

;; ======================================================
;; 2. EVIL MODE (Vim Bindings)
;; ======================================================
(use-package evil
  :init
  (setq evil-want-integration t
        evil-want-keybinding nil)
  :config
  (evil-mode 1))

(use-package evil-collection
  :after evil
  :config
  (evil-collection-init))

;; ======================================================
;; 3. GENERAL UI (Clean & Fast)
;; ======================================================
(menu-bar-mode -1)
(tool-bar-mode -1)
(scroll-bar-mode -1)
(setq inhibit-startup-screen t)
(setq display-line-numbers-type 'relative)
(global-display-line-numbers-mode 1)

;; ======================================================
;; 4. DASHBOARD (The Welcome Screen)
;; ======================================================
(use-package dashboard
  :ensure t
  :config
  (dashboard-setup-startup-hook)
  (setq dashboard-projects-backend 'projectile)

  ;; --- CRITICAL FIX: Force Dashboard on Startup ---
  (setq initial-buffer-choice (lambda () (get-buffer-create "*dashboard*")))

  ;; Layout & Icons
  (setq dashboard-startup-banner 'logo)
  (setq dashboard-center-content t)
  (setq dashboard-set-heading-icons t)
  (setq dashboard-set-file-icons t)
  (setq dashboard-content-width 100)

  ;; Force agenda lines to be plain strings with spaces (no tab alignment)
  (setq dashboard-agenda-show-time t)
  (setq dashboard-agenda-item-format "%-12s %-5s %s")
  (setq dashboard-agenda-prefix-format "  ")       ;; small indent, optional

  ;; Tabs are the enemy of stable centering math
  (setq tab-width 4)

  ;; Widgets (Recents, Agenda, Weather)
  (setq dashboard-items '((recents  . 5)
                          (projects . 5)
                          (agenda   . 5)
                          (bookmarks . 5)
                          (weather . t))) ;; Weather widget

  ;; Navigator Buttons (GitHub, Themes, Update)
  (setq dashboard-set-navigator t)
  (setq dashboard-navigator-buttons
        `((;; Button 1: GitHub
           (nil "GitHub" "Open GitHub"
                (lambda (&rest _) (browse-url "https://github.com")) 'github)
           ;; Button 2: Switch Theme
           (nil "Themes" "Switch Theme"
                (lambda (&rest _) (call-interactively 'load-theme)) 'palette)
           ;; Button 3: Update
           (nil "Update" "Update Packages"
                (lambda (&rest _) (auto-package-update-now)) 'sync))))

  ;; Footer (The Nerd Quotes)
  (setq dashboard-set-footer t)
  (setq dashboard-footer-messages
        '(;; NERD / MATH / LINUX
          "Also try Arch!"
          "Now with 100% more parentheses!"
          "Sudo make me a sandwich."
          "Left as an exercise for the reader."
          "There is no place like ~/"
          "Real programmers use :w"
          "Proof by intimidation."
          "Correlation does not imply causation!"
          "Segmentation fault (core dumped)."
          "Does P = NP?"
          "Reviewer #2 is watching."
          "Q.E.D."
          "M-x butterfly."
          "Stochastic processes are random... I think."
          "Check your axioms."
          "Don't drink and derive."
          "Panic kernel!"
          "std::cout << \"Hello World\";"
          "Have you updated your packages?"
          "RTFM!"
          "The proof is trivial."
          "Select * from ideas;"
          "chmod 777 (Dangerous!)"
          "Infinite loop detected..."
          ;; HALF LIFE / PORTAL
          "It's not... it's not shutting down!"
          "They're waiting for you Gordon, in the test chamber."
          "Have a very safe day."
          "Prepare for unforeseen consequences."
          "Science isn't about \"why\", it's about \"why not\"?"
          "The documentation is a lie."
          "Resonance Cascade in the kernel."
          "Made you look!"
          ;; TIPS
          "Tip: 'ci\"' changes inside quotes."
          "Tip: 'da(' deletes around parentheses."
          "Tip: 'dt)' deletes text until the next )."
          "Tip: 'fx' finds the next occurrence of character x."
          "Tip: 'zz' centers the line on screen."
          "Tip: 'TAB' folds/unfolds headings."
          "Tip: 'C-c C-s' schedules a task."
          "Tip: 'C-c C-d' sets a deadline."
	  "Some assembly required."
	  "This seemed like a good idea."
	  "Nice to \"C\" you."
	  "Buy low, sell high, right?"
	  "Works on my machine!"
	  "Kill the buffer, not the process."
	  "No mouse detected!"
	  "This is fine."
	  "Marked as duplicate."
	  "Closed. Off-topic."
	  "Have you tried turning it off and on again?"
	  "Open the pod bay doors."
	  "Go ahead, make my day."
	  "We're gonna need a bigger bloat."
	  "Shirely, you can't be serious."
	  "Mice? Where we're going, we don't need mice."
	  "Compilation failed: we'll get 'em next time."
	  "The numbers, Mason!"
	  "All Vimmied Up."
	  "Why so serious?"
	  "Source available!"
	  "I'd like to interject for a moment."
	  "Your machine, your rules."
	  "M-x psychoanalyze-pinhead."
	  "M-x pick up that can!"
	  "How do you turn this thing on?"
	  ))

  ;; ======================================================
  ;; ASYNC WEATHER WIDGET (No Lag)
  ;; ======================================================
  (defvar my/weather-cache "\n  Weather is loading..."
    "Stores the latest weather string so dashboard doesn't lag.")

  (defun my/update-weather-async ()
    "Fetch weather in the background without freezing Emacs."
    (make-process
     :name "fetch-weather"
     :buffer nil
     :command '("curl" "-s" "wttr.in/Stony+Brook?0QT")
     :filter (lambda (_proc string)
               (when (buffer-live-p (get-buffer "*dashboard*"))
                 (setq my/weather-cache (concat "\n" string))))))

  (defun my/dashboard-insert-weather (_list-size)
    "Insert the cached weather string instantly."
    (insert my/weather-cache))

  ;; Register the widget
  (add-to-list 'dashboard-item-generators '(weather . my/dashboard-insert-weather))

  ;; Update weather now, and then every hour (3600 seconds)
  (my/update-weather-async)
  (run-at-time "1 hour" 3600 #'my/update-weather-async))

;; Required for icons
(use-package all-the-icons :ensure t)

;; ======================================================
;; 5. VISUALS (Theme & Font)
;; ======================================================
(use-package doom-themes
  :ensure t
  :config
  (setq doom-themes-enable-bold t
        doom-themes-enable-italic t)
  (load-theme 'doom-one t)
  (doom-themes-visual-bell-config)
  (doom-themes-org-config))

;; JetBrains Mono Font
(defun my/set-font-faces ()
  (set-face-attribute 'default nil :font "JetBrains Mono" :height 110 :weight 'medium)
  (set-face-attribute 'fixed-pitch nil :font "JetBrains Mono" :height 110 :weight 'medium)
  (set-face-attribute 'variable-pitch nil :font "Sans Serif" :height 120 :weight 'regular))

(if (daemonp)
    (add-hook 'server-after-make-frame-hook #'my/set-font-faces)
  (my/set-font-faces))

;; ======================================================
;; 6. AUTO REVERT (Live Update)
;; ======================================================
(global-auto-revert-mode 1)
(setq global-auto-revert-non-file-buffers t)
(setq global-auto-revert-ignore-modes nil)

;; ======================================================
;; 7. LANGUAGES (LSP, SQL, LaTeX)
;; ======================================================
(use-package corfu
  :init (global-corfu-mode)
  :custom (corfu-auto t)
  (corfu-cycle t))

(use-package eglot
  :hook ((c-mode c++-mode python-mode) . eglot-ensure)
  :config (setq eglot-events-buffer-size 0))

(use-package pdf-tools
  :hook (pdf-view-mode . (lambda () (display-line-numbers-mode -1)))
  :config
  (pdf-tools-install)
  (setq-default pdf-view-display-size 'fit-page)
    (setq pdf-view-use-scaling t)
    (setq pdf-view-use-imagemagick nil)
  )

(use-package tex
  :ensure auctex
  :hook ((LaTeX-mode . turn-on-reftex)
         (LaTeX-mode . TeX-source-correlate-mode))
  :config
  (setq TeX-command-default "LatexMk")
  (add-to-list 'TeX-command-list
               '("LatexMk" "latexmk -pdf -interaction=nonstopmode -synctex=1 %s"
                 TeX-run-TeX nil t :help "Run latexmk"))
  (add-hook 'LaTeX-mode-hook
            (lambda () (add-hook 'after-save-hook #'TeX-command-master nil t)))
  (setq TeX-view-program-selection '((output-pdf "PDF Tools")))
  (setq TeX-source-correlate-start-server t)
  (add-hook 'TeX-after-compilation-finished-functions #'TeX-revert-document-buffer)
  (setq TeX-auto-save t
        TeX-parse-self t
        TeX-save-query nil
        TeX-show-compilation nil))
;; ======================================================
;; SNIPPETS (yasnippet)
;; ======================================================
(use-package yasnippet
  :ensure t
  :init
  ;; Define the directory BEFORE the mode loads
  (setq yas-snippet-dirs '("~/.emacs.d/snippets"))
  :config
  (yas-global-mode 1))

(use-package yasnippet-snippets
  :ensure t
  :after yasnippet)

(use-package sql
  :hook (sql-interactive-mode . (lambda () (toggle-truncate-lines t)))
  :config (setq sql-product 'sqlite))

;; ======================================================
;; 8. PRODUCTIVITY (Org Mode)
;; ======================================================
(use-package org
  :config
  (setq org-directory "~/Org")
  (setq org-agenda-files '("~/Org"))
  (setq org-startup-indented t)
  (setq org-hide-emphasis-markers t)
  (setq org-ellipsis " ▾")
  (setq org-todo-keywords
        '((sequence "TODO(t)" "PROJ(p)" "WAIT(w)" "|" "DONE(d)" "CANCELLED(c)"))))

;; ======================================================
;; GIT & PROJECTS (Magit + Projectile)
;; ======================================================
(use-package magit
  :ensure t
  :commands magit-status)

(use-package projectile
  :ensure t
  :init
  (projectile-mode +1)
  :config
  ;; Tell projectile where to look for code (optional, but speeds things up)
  (setq projectile-project-search-path '("~/MyCode" "~/src" "~/Documents/GitHub"))
  (setq projectile-switch-project-action #'projectile-dired))

;; Integrate Projectile with Dashboard
(use-package evil-org
  :ensure t
  :after org
  :hook (org-mode . (lambda () (evil-org-mode)))
  :config
  (require 'evil-org-agenda)
  (evil-org-agenda-set-keys))

(use-package org-journal
  :ensure t
  :defer t
  :config
  (setq org-journal-dir "~/Org/journal")
  (setq org-journal-date-format "%A, %d %B %Y")
  (setq org-journal-file-format "%Y%m%d.org"))

;; ======================================================
;; 9. KEYBINDINGS
;; ======================================================
;; Make 'SPC' the global leader key
(evil-set-leader 'normal (kbd "SPC"))

;; SPC d -> Dashboard (Fixed!)
(evil-define-key 'normal 'global
  (kbd "<leader>d") 'dashboard-open)

;; SPC t -> Switch Theme
(evil-define-key 'normal 'global
  (kbd "<leader>t") 'load-theme)

;; SPC g g -> Open Magit (Git Status)
(evil-define-key 'normal 'global
  (kbd "<leader>g g") 'magit-status)

(custom-set-variables
 ;; custom-set-variables was added by Custom.
 ;; If you edit it by hand, you could mess it up, so be careful.
 ;; Your init file should contain only one such instance.
 ;; If there is more than one, they won't work right.
 '(package-selected-packages nil))

(custom-set-faces
 ;; custom-set-faces was added by Custom.
 ;; If you edit it by hand, you could mess it up, so be careful.
 ;; Your init file should contain only one such instance.
 ;; If there is more than one, they won't work right.
 )
