;;; init-dev-desk.el --- Dev desk: TeX documents & code projects -*- lexical-binding: t; -*-

;;; Commentary:
;; A third desk off the home dashboard (after the Notes desk), for
;; quickly jumping into LaTeX documents and Python/C++ code projects.
;; Deliberately does NOT touch LSP/completion setup -- `eglot' + `corfu'
;; are already fully wired for Python/C++ in `init-completion.el', with
;; `pylsp'/`clangd' both on PATH, confirmed working end to end. This
;; module is purely quick navigation to the right project root, same
;; reuse strategy as `init-notes-desk.el': the box-card layout and the
;; keyboard-navigation layer both live in `init-dashboard.el' and are
;; generic over the current buffer.
;;
;; Keys: SPC o d  ·  dashboard "Dev" pill  ·  RET/click open  ·  q back

;;; Code:

(require 'init-dashboard)
(require 'projectile)

(defconst my/dev-desk-buffer-name "*dev-desk*")

(defgroup my-dev-desk nil
  "Dev desk: TeX documents & code projects."
  :group 'applications)

(defcustom my/dev-tex-project-dirs '("~/School/Qualifying Exams")
  "Known LaTeX project directories.
Not auto-discovered: none of these are git repos, and there's no
marker file reliable enough to scan for without false positives (a
leftover Gummi template turned up during investigation). Extend by
hand, or via the desk's \"New TeX Project\" quick action."
  :type '(repeat directory)
  :group 'my-dev-desk)

(defcustom my/dev-code-root "~/Repositories/"
  "Root of the code workspace.
Real project directories sit two levels down (a category folder, then
the actual project, e.g. `crypto/eth-solana-fees') -- confirmed
against what's actually on disk, and most of them aren't git repos
either (mainly the Python/crypto and C++/physics-sim ones), so this is
scanned by directory structure rather than relying on
`projectile-discover-projects-in-directory''s VCS-marker detection."
  :type 'directory
  :group 'my-dev-desk)

;; ---------------------------------------------------------------------
;; Data
;; ---------------------------------------------------------------------

(defconst my/dev--noise-names
  '("__pycache__" "node_modules" "build" "dist" ".git" ".venv" "venv" "ltximg")
  "Subdirectory names never worth listing as a project.")

(defun my/dev--listable-p (name)
  (not (or (string-prefix-p "." name)
           (member name my/dev--noise-names))))

(defun my/dev--tex-project-entries ()
  "List of (LABEL . DIR) for each configured TeX project directory
that actually exists."
  (delq nil
        (mapcar (lambda (d)
                  (let ((dir (expand-file-name d)))
                    (when (file-directory-p dir)
                      (cons (file-name-nondirectory (directory-file-name dir)) dir))))
                my/dev-tex-project-dirs)))

(defun my/dev--code-project-entries ()
  "List of (LABEL . DIR), one per project two levels under
`my/dev-code-root' (category/project), matching the real structure on
disk -- most of these aren't git repos, so this walks the filesystem
directly instead of relying on projectile's VCS-marker discovery."
  (let ((root (expand-file-name my/dev-code-root)))
    (when (file-directory-p root)
      (let (out)
        (dolist (cat (directory-files root nil directory-files-no-dot-files-regexp))
          (when (my/dev--listable-p cat)
            (let ((cat-dir (expand-file-name cat root)))
              (when (file-directory-p cat-dir)
                (dolist (proj (directory-files cat-dir nil directory-files-no-dot-files-regexp))
                  (when (and (my/dev--listable-p proj)
                             (file-directory-p (expand-file-name proj cat-dir)))
                    (push (cons (format "%s/%s" cat proj)
                                (expand-file-name proj cat-dir))
                          out)))))))
        (nreverse out)))))

(defun my/dev--open-project (dir)
  "Register DIR with projectile (if not already known) and switch to it."
  (let ((dir (file-name-as-directory (expand-file-name dir))))
    (projectile-add-known-project dir)
    (projectile-switch-project-by-name dir)))

;; ---------------------------------------------------------------------
;; Card rendering
;; ---------------------------------------------------------------------

(defun my/dev--tex-card-lines (width)
  (let ((entries (my/dev--tex-project-entries)))
    (my/dash--card
     "TeX Projects"
     (when entries
       (mapcar
        (lambda (e)
          (my/dash--actionable
           (car e)
           (lambda (&rest _) (interactive) (my/dev--open-project (cdr e)))
           "Open this LaTeX project"))
        entries))
     width)))

(defun my/dev--code-card-lines (width)
  (let ((entries (my/dev--code-project-entries)))
    (my/dash--card
     "Code Repositories"
     (when entries
       (mapcar
        (lambda (e)
          (my/dash--actionable
           (car e)
           (lambda (&rest _) (interactive) (my/dev--open-project (cdr e)))
           "Open this project"))
        entries))
     width)))

;; ---------------------------------------------------------------------
;; Quick actions + build
;; ---------------------------------------------------------------------

(defun my/dev--new-tex-project ()
  (interactive)
  (let ((dir (read-directory-name "TeX project directory: ")))
    (add-to-list 'my/dev-tex-project-dirs dir)
    (my/dev--open-project dir)))

(defun my/dev--new-code-project ()
  (interactive)
  (let ((dir (read-directory-name "Code project directory: " my/dev-code-root)))
    (unless (file-directory-p dir)
      (make-directory dir t))
    (my/dev--open-project dir)))

(defun my/dev--insert-quick-actions ()
  (let* ((bg (my/dash--color 'dashboard-pill :background))
         (fg (my/dash--color 'dashboard-pill :foreground))
         (row (concat
               (my/dash--button-string "New TeX Project" bg fg
                                        (lambda (&rest _) (interactive) (my/dev--new-tex-project))
                                        "Register and open a LaTeX project directory")
               (my/dash--button-string "New Code Project" bg fg
                                        (lambda (&rest _) (interactive) (my/dev--new-code-project))
                                        "Create/open a project under ~/Repositories/")
               (my/dash--button-string "Learning" bg fg
                                        (lambda (&rest _) (interactive) (my/learning-open))
                                        "Open the Learning Desk")
               (my/dash--button-string "Home" bg fg
                                        (lambda (&rest _) (interactive) (my/dash-open))
                                        "Back to the home dashboard")))
         (pad (max 0 (round (/ (- my/dash-width (my/dash--pixel-cols row)) 2)))))
    (insert (make-string pad ?\s) row)
    (insert "\n\n")))

(defun my/dev-desk--build ()
  "Build (or rebuild) the *dev-desk* buffer content, preserving
keyboard focus -- mirrors `my/notes-desk--build''s structure exactly."
  (let ((buf (get-buffer-create my/dev-desk-buffer-name)))
    (with-current-buffer buf
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert "\n\n")
        (my/dash--insert-line
         (my/dash--center-in-block
          (propertize "Dev" 'face 'dashboard-banner-logo-title)))
        (my/dash--insert-line
         (my/dash--center-in-block
          (propertize "TeX Documents  \xb7  Code Projects"
                      'face 'dashboard-no-items-face)))
        (insert "\n")

        (my/dev--insert-quick-actions)

        (let ((col (/ (- my/dash-width 2) 2)))
          (my/dash--insert-two-cards (my/dev--tex-card-lines col)
                                      (my/dev--code-card-lines col)))
        (insert "\n")

        (my/dash--insert-line
         (my/dash--center-in-block
          (propertize "Ship it, then prove it"
                      'face 'dashboard-footer-face)))
        (insert "\n")

        (my/dash--vertically-center (point-min) (point-max))
        (my/dash--apply-alignment (point-min) (point-max))

        (my/dev-desk-mode)
        (my/dash--apply-focus)))
    buf))

(defun my/dev-desk-open ()
  "Open (or rebuild) the Dev desk, switching to it."
  (interactive)
  (switch-to-buffer (my/dev-desk--build)))

(defalias 'my/dev-desk-refresh #'my/dev-desk-open)

(define-derived-mode my/dev-desk-mode special-mode "Dev"
  "Major mode for the Dev desk (TeX documents & code projects)."
  (setq buffer-read-only t
        truncate-lines t
        cursor-type nil)
  (display-line-numbers-mode -1)
  ;; `evil-define-key', not plain `define-key' -- see the identical note
  ;; on `my/dash-mode' (HANDOFF.md bug #1).
  (evil-define-key '(normal motion) my/dev-desk-mode-map
    (kbd "g") #'my/dev-desk-refresh
    (kbd "q") #'quit-window
    (kbd "TAB") #'my/dash-next-action
    (kbd "<tab>") #'my/dash-next-action
    (kbd "j") #'my/dash-next-action
    (kbd "S-TAB") #'my/dash-prev-action
    (kbd "<backtab>") #'my/dash-prev-action
    (kbd "k") #'my/dash-prev-action
    (kbd "RET") #'my/dash--activate-at-point
    (kbd "<return>") #'my/dash--activate-at-point)
  (define-key my/dev-desk-mode-map [mouse-1] #'my/dash--activate-at-point))

(when (fboundp 'evil-define-key)
  (evil-define-key 'normal 'global (kbd "<leader>o d") #'my/dev-desk-open))

(provide 'init-dev-desk)
;;; init-dev-desk.el ends here
