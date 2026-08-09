;;; init-notes-desk.el --- PhD notes desk: courses, study, bibliography -*- lexical-binding: t; -*-

;;; Commentary:
;; A second "desk" off the home dashboard, for the different faces of
;; Jacob's PhD work that don't fit a single flat note list:
;;   · Courses       -- ~/Org/courses/ (class material)
;;   · Independent Study -- ~/Org/roam/, grouped by full subject path
;;   · Papers & Bibliography -- citar entries (a growing lit-review base)
;;   · Topics        -- roam subject tree, opens the drill-down browser
;;
;; Subjects can nest to any depth (~/Org/roam/Machine-Learning/
;; Optimization/Convex/...) -- `my/notes-new-note' always took a
;; slash-separated SUBJECT, but completion only offered top-level
;; folders and there was no way to *see* the tree. Two additions fix
;; that:
;;   · The Topics browser (`my/notes-browser-open') -- a second desk
;;     buffer that lets you descend into subsections one level at a
;;     time (RET), climb back out (`u'), and file a new note right
;;     where you're standing (`n'), with a breadcrumb header the whole
;;     way. `my/notes--all-subject-paths' recursively lists every
;;     existing subject path so `my/notes-new-note''s completion offers
;;     the full tree, not just the top level.
;;   · In-note navigation (bottom of this file) -- any roam note gets a
;;     header-line breadcrumb (subject path + title + sibling position)
;;     plus `C-c n n'/`C-c n p' to cycle to the next/previous note in
;;     the same subsection and `C-c n u' to jump back to the browser at
;;     exactly that spot.
;;
;; Deliberately reuses the home dashboard's own building blocks instead
;; of reimplementing them: the box-card layout primitives
;; (`my/dash--card' & friends) and the keyboard-navigation layer built
;; for the dashboard (`my/dash-next-action'/`my/dash-prev-action'/
;; `my/dash--apply-focus'/`my/dash--activate-at-point') are both generic
;; over the current buffer, not dashboard-specific -- so this desk (and
;; the Topics browser) get full TAB/j/k navigation and the focus
;; highlight for free just by propertizing text the same way
;; (`my/dash-action'/`my/dash-label').
;;
;; Keys: SPC o o  ·  dashboard "Notes" pill  ·  RET/click open  ·  q back

;;; Code:

(require 'init-dashboard)
(require 'org-roam)

(defconst my/notes-desk-buffer-name "*notes-desk*")

;; ---------------------------------------------------------------------
;; Data
;; ---------------------------------------------------------------------

(defun my/notes--org-directory ()
  (or (bound-and-true-p org-directory) "~/Org"))

(defun my/notes--courses-dir ()
  (expand-file-name "courses" (my/notes--org-directory)))

(defun my/notes--roam-dir ()
  (expand-file-name "roam" (my/notes--org-directory)))

(defun my/notes--subdirs (dir)
  "Direct subdirectories of DIR, excluding dotfiles/`ltximg', sorted."
  (when (file-directory-p dir)
    (sort
     (seq-filter
      (lambda (name)
        (let ((f (expand-file-name name dir)))
          (and (file-directory-p f)
               (not (string-match-p "\\`\\.\\|\\`ltximg\\'" name)))))
      (directory-files dir nil directory-files-no-dot-files-regexp))
     #'string<)))

(defun my/notes--dir-org-files (dir)
  "Direct `.org' filenames in DIR (not recursive), newest-mtime first."
  (when (file-directory-p dir)
    (sort
     (seq-filter (lambda (name) (string-match-p "\\.org\\'" name))
                 (directory-files dir nil directory-files-no-dot-files-regexp))
     (lambda (a b)
       (time-less-p (nth 5 (file-attributes (expand-file-name b dir)))
                    (nth 5 (file-attributes (expand-file-name a dir))))))))

(defun my/notes--count-org-recursive (dir)
  "Total count of `.org' files under DIR, including subsections."
  (if (not (file-directory-p dir))
      0
    (+ (length (my/notes--dir-org-files dir))
       (apply #'+ (mapcar (lambda (name)
                             (my/notes--count-org-recursive (expand-file-name name dir)))
                           (my/notes--subdirs dir))))))

(defun my/notes--path-dir (path)
  "Absolute directory for PATH, a list of subject-path components
relative to roam/ (nil means roam/ itself)."
  (if path
      (expand-file-name (mapconcat #'identity path "/") (my/notes--roam-dir))
    (my/notes--roam-dir)))

(defun my/notes--all-subject-paths (&optional dir prefix)
  "All existing subject paths under roam/, slash-joined, any depth --
e.g. (\"Machine-Learning\" \"Machine-Learning/Optimization\" ...).
Used so `my/notes-new-note''s completion sees the whole subject tree,
not just top-level folders."
  (let* ((dir (or dir (my/notes--roam-dir)))
         (prefix (or prefix ""))
         out)
    (dolist (name (my/notes--subdirs dir))
      (let* ((full (expand-file-name name dir))
             (rel (if (string-empty-p prefix) name (concat prefix "/" name))))
        (push rel out)
        (setq out (append (my/notes--all-subject-paths full rel) out))))
    (nreverse out)))

(defun my/notes--file-title (file)
  "FILE's `#+title:', or its filename if that can't be found quickly."
  (or (ignore-errors
        (with-temp-buffer
          (insert-file-contents file nil 0 2000)
          (when (re-search-forward "^#\\+title:[ \t]*\\(.*\\)$" nil t)
            (string-trim (match-string 1)))))
      (file-name-sans-extension (file-name-nondirectory file))))

(defun my/notes--course-entries ()
  "List of (LABEL . PATH), one per course under ~/Org/courses/.
A bare `.org' file is its own entry; a subdirectory's entry opens its
first (alphabetically) `.org' file -- skips backup/autosave/lock
clutter and doesn't need to know about a course's internal layout."
  (let ((dir (my/notes--courses-dir)))
    (when (file-directory-p dir)
      (delq nil
            (mapcar
             (lambda (name)
               (let ((f (expand-file-name name dir)))
                 (cond
                  ((file-directory-p f)
                   (let ((first-org (car (sort (directory-files f t "\\.org\\'") #'string<))))
                     (when first-org (cons name first-org))))
                  ((string-match-p "\\.org\\'" name)
                   (cons (file-name-sans-extension name) f)))))
             (sort
              (seq-remove
               (lambda (name) (string-match-p "\\`\\.\\|~\\'\\|\\`#.*#\\'" name))
               (directory-files dir nil directory-files-no-dot-files-regexp))
              #'string<))))))

(defun my/notes--roam-topic (node)
  "Full subject breadcrumb for NODE relative to roam/, e.g.
\"Machine-Learning  ›  Optimization\" -- the *whole* relative directory
path, not just the immediate parent's basename, so notes filed several
subsections deep still group under a distinct, unambiguous topic
instead of collapsing onto a shared leaf directory name."
  (let* ((dir (file-name-directory (org-roam-node-file node)))
         (roam-dir (file-name-as-directory (my/notes--roam-dir)))
         (rel (if (string-prefix-p roam-dir dir)
                  (directory-file-name (substring dir (length roam-dir)))
                (directory-file-name dir))))
    (mapconcat #'identity (split-string rel "/" t) "  ›  ")))

(defun my/notes--roam-nodes-by-topic ()
  "Alist of (TOPIC . NODES) -- file-level roam nodes only, each
topic's nodes newest-first. Same source data as the home dashboard's
`my/dash-notes', just organized by topic instead of flattened."
  (when (fboundp 'org-roam-node-list)
    (let ((by-topic (make-hash-table :test 'equal)))
      (dolist (n (seq-filter (lambda (n) (zerop (org-roam-node-level n)))
                              (org-roam-node-list)))
        (push n (gethash (my/notes--roam-topic n) by-topic)))
      (let (out)
        (maphash
         (lambda (topic nodes)
           (push (cons topic
                       (sort nodes (lambda (a b)
                                     (time-less-p (org-roam-node-file-mtime b)
                                                  (org-roam-node-file-mtime a)))))
                 out))
         by-topic)
        (sort out (lambda (a b) (string< (car a) (car b))))))))

(defun my/notes--roam-topic-dirs ()
  "List of (TOPIC . COUNT) for each top-level ~/Org/roam/ subdirectory.
COUNT includes notes in subsections nested under it, not just notes
filed directly there."
  (let ((dir (my/notes--roam-dir)))
    (mapcar (lambda (name)
              (cons name (my/notes--count-org-recursive (expand-file-name name dir))))
            (my/notes--subdirs dir))))

(defvar my/notes--default-subject nil
  "Dynamic default SUBJECT for the next `my/notes-new-note' prompt.
Let-bound by the Topics browser's \"New Note Here\" so the subject
field starts pre-filled with wherever you're currently browsing,
instead of making you retype the path.")

(defun my/notes--existing-subjects ()
  "Every existing subject path under roam/, any depth, for completion
in `my/notes-new-note'."
  (my/notes--all-subject-paths))

(defun my/notes-new-note (title subject &optional tags)
  "Create a new roam note titled TITLE, filed under SUBJECT.
Replaces picking a letter from the old hardcoded
`org-roam-capture-templates' (one entry per subject, requiring an
elisp edit to add a new one): SUBJECT is completed against existing
roam/ subject folders but not restricted to them -- typing a name
that doesn't exist yet just creates that folder on the spot, and a
slash-separated SUBJECT (e.g. \"Machine-Learning/Optimization\") files
into a nested subsection the same way. TAGS, if given, is a
space-separated string written out as `#+filetags:'.

Frontmatter matches the existing notes exactly (`:ID:' via
`org-id-new', timestamp-prefixed filename via
`org-roam-node-slugify') so this file is indistinguishable from one
made through capture -- `org-roam-db-update-file' registers it with
org-roam immediately rather than waiting on the async file-watcher."
  (interactive
   (list (read-string "Note title: ")
         (completing-read "Subject (existing or new): "
                           (my/notes--existing-subjects)
                           nil nil my/notes--default-subject)
         (let ((s (read-string "Tags (space-separated, optional): ")))
           (and (not (string-empty-p (string-trim s))) (string-trim s)))))
  (require 'org-id)
  (let* ((dir (expand-file-name subject (my/notes--roam-dir)))
         (slug (org-roam-node-slugify title))
         (fname (format "%s-%s.org" (format-time-string "%Y%m%d%H%M%S") slug))
         (path (expand-file-name fname dir)))
    (make-directory dir t)
    (find-file path)
    (insert ":PROPERTIES:\n:ID:       " (org-id-new) "\n:END:\n"
            "#+title: " title "\n")
    (when tags
      (insert "#+filetags: :" (mapconcat #'identity (split-string tags) ":") ":\n"))
    (insert "\n")
    (save-buffer)
    (org-roam-db-update-file path)
    (goto-char (point-max))
    (message "Created \"%s\" under %s" title subject)))

(defun my/notes--citar-entries (&optional limit)
  "List of (KEY TITLE AUTHOR) for citar bibliography entries, or nil."
  (when (and (fboundp 'citar-get-entries) (fboundp 'citar-get-value))
    (let (out)
      (maphash
       (lambda (key entry)
         (push (list key
                     (or (citar-get-value "title" entry) key)
                     (citar-get-value "author" entry))
               out))
       (citar-get-entries))
      (setq out (nreverse out))
      (if limit (seq-take out limit) out))))

(defun my/notes--open-citekey (key)
  "Open KEY's associated resource via citar; fall back to jumping to
its entry in bibliography.bib if it has no file/note/link attached yet."
  (condition-case nil
      (citar-open (list key))
    (error
     (find-file (expand-file-name "bibliography.bib" (my/notes--org-directory)))
     (goto-char (point-min))
     (unless (search-forward (format "{%s," key) nil t)
       (message "citekey %s not found in bibliography.bib" key)))))

;; ---------------------------------------------------------------------
;; Card rendering
;; ---------------------------------------------------------------------

(defun my/notes--courses-card-lines (width)
  (let ((entries (my/notes--course-entries)))
    (my/dash--card
     "Courses"
     (when entries
       (mapcar
        (lambda (e)
          (my/dash--actionable
           (car e)
           (lambda (&rest _) (interactive) (find-file (cdr e)))
           "Open this course"))
        entries))
     width)))

(defun my/notes--study-card-lines (width)
  (let ((by-topic (my/notes--roam-nodes-by-topic))
        (lines nil))
    (dolist (group by-topic)
      (push (propertize (car group) 'face 'dashboard-navigator) lines)
      (dolist (n (seq-take (cdr group) 3))
        (push (my/dash--actionable
               (concat "  " (org-roam-node-title n))
               (lambda (&rest _) (interactive) (org-roam-node-visit n))
               "Open this note")
              lines)))
    (my/dash--card "Independent Study" (nreverse lines) width)))

(defun my/notes--papers-card-lines (width)
  (let ((entries (my/notes--citar-entries 8)))
    (my/dash--card
     "Papers & Bibliography"
     (if entries
         (mapcar
          (lambda (e)
            (let ((key (nth 0 e)) (title (nth 1 e)) (author (nth 2 e)))
              (my/dash--actionable
               (if author (format "%s -- %s" title author) title)
               (lambda (&rest _) (interactive) (my/notes--open-citekey key))
               "Open this paper's file/note/link"
               title)))
          entries)
       (list
        (propertize "No entries yet." 'face 'dashboard-no-items-face)
        (propertize "C-c b b to cite, or edit bibliography.bib directly."
                    'face 'dashboard-no-items-face)))
     width)))

(defun my/notes--topics-card-lines (width)
  (let ((topics (my/notes--roam-topic-dirs)))
    (my/dash--card
     "Topics"
     (when topics
       (mapcar
        (lambda (tc)
          (let ((topic (car tc)))
            (my/dash--actionable
             (format "%s (%d)" topic (cdr tc))
             (lambda (&rest _) (interactive) (my/notes-browser-open (list topic)))
             "Drill into this subject's subsections and notes"
             topic)))
        topics))
     width)))

;; ---------------------------------------------------------------------
;; Quick actions + build
;; ---------------------------------------------------------------------

(defun my/notes--insert-quick-actions ()
  (let* ((bg (my/dash--color 'dashboard-pill :background))
         (fg (my/dash--color 'dashboard-pill :foreground))
         (row (concat
               (my/dash--button-string "New Note" bg fg
                                        (lambda (&rest _) (interactive) (call-interactively #'my/notes-new-note))
                                        "Create a note, filed under any subject (existing or new)")
               (my/dash--button-string "Add Paper" bg fg
                                        (lambda (&rest _)
                                          (interactive)
                                          (find-file (expand-file-name
                                                      "bibliography.bib" (my/notes--org-directory)))
                                          (goto-char (point-max)))
                                        "Add a new bibliography entry")
               (my/dash--button-string "Capture" bg fg
                                        (lambda (&rest _) (interactive) (org-capture))
                                        "Org capture")
               (my/dash--button-string "Browse Topics" bg fg
                                        (lambda (&rest _) (interactive) (my/notes-browser-open))
                                        "Drill into subjects and subsections")
               (my/dash--button-string "Home" bg fg
                                        (lambda (&rest _) (interactive) (my/dash-open))
                                        "Back to the home dashboard")))
         (pad (max 0 (round (/ (- my/dash-width (my/dash--pixel-cols row)) 2)))))
    (insert (make-string pad ?\s) row)
    (insert "\n\n")))

(defun my/notes-desk--build ()
  "Build (or rebuild) the *notes-desk* buffer content, preserving
keyboard focus -- mirrors `my/dash--build''s structure exactly."
  (let ((buf (get-buffer-create my/notes-desk-buffer-name)))
    (with-current-buffer buf
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert "\n\n")
        (my/dash--insert-line
         (my/dash--center-in-block
          (propertize "Notes" 'face 'dashboard-banner-logo-title)))
        (my/dash--insert-line
         (my/dash--center-in-block
          (propertize "Courses  \xb7  Independent Study  \xb7  Papers"
                      'face 'dashboard-no-items-face)))
        (insert "\n")

        (my/notes--insert-quick-actions)

        (let ((col (/ (- my/dash-width 2) 2)))
          (my/dash--insert-two-cards (my/notes--courses-card-lines col)
                                      (my/notes--study-card-lines col))
          (insert "\n")
          (my/dash--insert-two-cards (my/notes--papers-card-lines col)
                                      (my/notes--topics-card-lines col)))
        (insert "\n")

        (my/dash--insert-line
         (my/dash--center-in-block
          (propertize "The unexamined thesis is not worth defending"
                      'face 'dashboard-footer-face)))
        (insert "\n")

        (my/dash--vertically-center (point-min) (point-max))
        (my/dash--apply-alignment (point-min) (point-max))

        (my/notes-desk-mode)
        (my/dash--apply-focus)))
    buf))

(defun my/notes-desk-open ()
  "Open (or rebuild) the Notes desk, switching to it."
  (interactive)
  (switch-to-buffer (my/notes-desk--build)))

(defalias 'my/notes-desk-refresh #'my/notes-desk-open)

(define-derived-mode my/notes-desk-mode special-mode "Notes"
  "Major mode for the PhD notes desk (courses/study/bibliography)."
  (setq buffer-read-only t
        truncate-lines t
        cursor-type nil)
  (display-line-numbers-mode -1)
  ;; `evil-define-key', not plain `define-key' -- see the identical note
  ;; on `my/dash-mode' (HANDOFF.md bug #1: evil's normal-state map
  ;; otherwise shadows a plain major-mode keymap for g/j/k/etc).
  (evil-define-key '(normal motion) my/notes-desk-mode-map
    (kbd "g") #'my/notes-desk-refresh
    (kbd "q") #'quit-window
    (kbd "TAB") #'my/dash-next-action
    (kbd "<tab>") #'my/dash-next-action
    (kbd "j") #'my/dash-next-action
    (kbd "S-TAB") #'my/dash-prev-action
    (kbd "<backtab>") #'my/dash-prev-action
    (kbd "k") #'my/dash-prev-action
    (kbd "RET") #'my/dash--activate-at-point
    (kbd "<return>") #'my/dash--activate-at-point)
  (define-key my/notes-desk-mode-map [mouse-1] #'my/dash--activate-at-point))

(when (fboundp 'evil-define-key)
  (evil-define-key 'normal 'global (kbd "<leader>o o") #'my/notes-desk-open))

;; ---------------------------------------------------------------------
;; Topics browser -- drill-down navigation of the roam/ subject tree
;; ---------------------------------------------------------------------
;; A subject can nest to any depth (Machine-Learning/Optimization/
;; Convex/...); `my/notes--topics-card-lines' only shows the top level.
;; This is a second desk buffer, built with the exact same primitives,
;; that lets you walk down into subsections one at a time instead.

(defconst my/notes-browser-buffer-name "*notes-browser*")

(defvar my/notes-browser--path nil
  "Current location in the subject tree: a list of path components
relative to roam/, root = nil. Not buffer-local for the same reason
`my/dash--focus-index-table' isn't (see its comment in
init-dashboard.el) -- rebuilding this single shared buffer re-runs its
major mode, which would otherwise reset a buffer-local path on every
`g' refresh.")

(defun my/notes-browser--breadcrumb ()
  (if my/notes-browser--path
      (concat "Topics  ›  " (mapconcat #'identity my/notes-browser--path "  ›  "))
    "Topics"))

(defun my/notes-browser--subsections-card-lines (width)
  (let* ((dir (my/notes--path-dir my/notes-browser--path))
         (subs (my/notes--subdirs dir)))
    (my/dash--card
     "Subsections"
     (when subs
       (mapcar
        (lambda (name)
          (let ((count (my/notes--count-org-recursive (expand-file-name name dir))))
            (my/dash--actionable
             (format "%s (%d)" name count)
             (lambda (&rest _)
               (interactive)
               (setq my/notes-browser--path (append my/notes-browser--path (list name)))
               (my/notes-browser--build))
             "Descend into this subsection"
             name)))
        subs))
     width)))

(defun my/notes-browser--notes-card-lines (width)
  (let* ((dir (my/notes--path-dir my/notes-browser--path))
         (files (my/notes--dir-org-files dir)))
    (my/dash--card
     "Notes Here"
     (when files
       (mapcar
        (lambda (name)
          (let* ((full (expand-file-name name dir))
                 (title (my/notes--file-title full)))
            (my/dash--actionable
             title
             (lambda (&rest _) (interactive) (find-file full))
             "Open this note"
             title)))
        files))
     width)))

(defun my/notes-browser-new-note-here ()
  "Create a new note filed under the subject currently being browsed."
  (interactive)
  (let ((my/notes--default-subject (mapconcat #'identity my/notes-browser--path "/")))
    (call-interactively #'my/notes-new-note)))

(defun my/notes-browser-up ()
  "Climb one level up the subject tree."
  (interactive)
  (if (null my/notes-browser--path)
      (message "Already at the top of Topics")
    (setq my/notes-browser--path (butlast my/notes-browser--path))
    (my/notes-browser--build)))

(defun my/notes-browser-refresh ()
  (interactive)
  (my/notes-browser--build))

(defun my/notes-browser--insert-quick-actions ()
  (let* ((bg (my/dash--color 'dashboard-pill :background))
         (fg (my/dash--color 'dashboard-pill :foreground))
         (row (concat
               (my/dash--button-string "New Note Here" bg fg
                                        (lambda (&rest _)
                                          (interactive)
                                          (my/notes-browser-new-note-here))
                                        "Create a note filed right here")
               (if my/notes-browser--path
                   (my/dash--button-string "Up" bg fg
                                            (lambda (&rest _) (interactive) (my/notes-browser-up))
                                            "Climb one level up the subject tree")
                 "")
               (my/dash--button-string "Notes Desk" bg fg
                                        (lambda (&rest _) (interactive) (my/notes-desk-open))
                                        "Back to the Notes desk")))
         (pad (max 0 (round (/ (- my/dash-width (my/dash--pixel-cols row)) 2)))))
    (insert (make-string pad ?\s) row)
    (insert "\n\n")))

(defun my/notes-browser--build ()
  "Build (or rebuild) the *notes-browser* buffer at `my/notes-browser--path'."
  (let ((buf (get-buffer-create my/notes-browser-buffer-name)))
    (with-current-buffer buf
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert "\n\n")
        (my/dash--insert-line
         (my/dash--center-in-block
          (propertize (my/notes-browser--breadcrumb) 'face 'dashboard-banner-logo-title)))
        (insert "\n")

        (my/notes-browser--insert-quick-actions)

        (let ((col (/ (- my/dash-width 2) 2)))
          (my/dash--insert-two-cards (my/notes-browser--subsections-card-lines col)
                                      (my/notes-browser--notes-card-lines col)))
        (insert "\n")

        (my/dash--vertically-center (point-min) (point-max))
        (my/dash--apply-alignment (point-min) (point-max))

        (my/notes-browser-mode)
        (my/dash--apply-focus)))
    buf))

(defun my/notes-browser-open (&optional path)
  "Open the Topics browser, at PATH (a list of subject components) if
given, otherwise at the root."
  (interactive)
  (setq my/notes-browser--path path)
  (switch-to-buffer (my/notes-browser--build)))

(define-derived-mode my/notes-browser-mode special-mode "Topics"
  "Major mode for the drill-down subject-tree browser."
  (setq buffer-read-only t
        truncate-lines t
        cursor-type nil)
  (display-line-numbers-mode -1)
  (evil-define-key '(normal motion) my/notes-browser-mode-map
    (kbd "g") #'my/notes-browser-refresh
    (kbd "u") #'my/notes-browser-up
    (kbd "n") #'my/notes-browser-new-note-here
    (kbd "q") #'my/notes-desk-open
    (kbd "TAB") #'my/dash-next-action
    (kbd "<tab>") #'my/dash-next-action
    (kbd "j") #'my/dash-next-action
    (kbd "S-TAB") #'my/dash-prev-action
    (kbd "<backtab>") #'my/dash-prev-action
    (kbd "k") #'my/dash-prev-action
    (kbd "RET") #'my/dash--activate-at-point
    (kbd "<return>") #'my/dash--activate-at-point)
  (define-key my/notes-browser-mode-map [mouse-1] #'my/dash--activate-at-point))

(global-set-key (kbd "C-c n t") #'my/notes-browser-open)

;; ---------------------------------------------------------------------
;; In-note navigation -- breadcrumb header line + sibling cycling
;; ---------------------------------------------------------------------
;; While actually editing a note (not browsing the desk), show where it
;; sits in the subject tree and make it cheap to move to the next note
;; over without detouring through the browser: `C-c n n'/`C-c n p' cycle
;; siblings in the same subsection, `C-c n u' jumps to the browser at
;; exactly this spot.

(defface my/notes-breadcrumb-face
  '((t :inherit dashboard-navigator))
  "Face for the subject breadcrumb in a note's header line.")

(defun my/notes--file-under-roam-p (file)
  (and file
       (string-prefix-p (file-name-as-directory (my/notes--roam-dir))
                         (expand-file-name file))))

(defun my/notes--file-relative-components (file)
  "Subject-path components of FILE's directory, relative to roam/, or
nil if FILE is filed directly in roam/ (or isn't under it at all)."
  (when (my/notes--file-under-roam-p file)
    (let* ((roam-dir (file-name-as-directory (my/notes--roam-dir)))
           (rel-dir (file-name-directory (expand-file-name file)))
           (rel (directory-file-name (substring rel-dir (length roam-dir)))))
      (unless (string-empty-p rel) (split-string rel "/" t)))))

(defun my/notes--dir-org-files-sorted (dir)
  "Sorted (alphabetical) `.org' filenames in DIR."
  (sort (my/notes--dir-org-files dir) #'string<))

(defun my/notes--breadcrumb-header ()
  (let* ((file buffer-file-name)
         (comps (my/notes--file-relative-components file))
         (dir (file-name-directory (expand-file-name file)))
         (files (my/notes--dir-org-files-sorted dir))
         (cur (file-name-nondirectory file))
         (idx (seq-position files cur #'string=)))
    (concat
     "  "
     (propertize (if comps (mapconcat #'identity comps "  ›  ") "Topics")
                 'face 'my/notes-breadcrumb-face)
     "  ·  "
     (propertize (my/notes--file-title file) 'face 'bold)
     (propertize (format "   (%d/%d)" (if idx (1+ idx) 1) (max 1 (length files)))
                 'face 'dashboard-no-items-face)
     (propertize "    C-c n p prev  ·  C-c n n next  ·  C-c n u up"
                 'face 'dashboard-no-items-face))))

(defun my/notes--maybe-setup-header ()
  (when (my/notes--file-under-roam-p buffer-file-name)
    (setq header-line-format '(:eval (my/notes--breadcrumb-header)))))

(add-hook 'org-mode-hook #'my/notes--maybe-setup-header)

(defun my/notes--goto-sibling (offset)
  (if (not (my/notes--file-under-roam-p buffer-file-name))
      (message "Not inside a roam note")
    (let* ((dir (file-name-directory (expand-file-name buffer-file-name)))
           (files (my/notes--dir-org-files-sorted dir))
           (cur (file-name-nondirectory buffer-file-name))
           (pos (seq-position files cur #'string=)))
      (if (or (not pos) (< (length files) 2))
          (message "No other notes in this subsection")
        (find-file (expand-file-name (nth (mod (+ pos offset) (length files)) files) dir))))))

(defun my/notes-next-sibling ()
  "Visit the next note (alphabetically) in this note's own subsection."
  (interactive)
  (my/notes--goto-sibling 1))

(defun my/notes-prev-sibling ()
  "Visit the previous note (alphabetically) in this note's own subsection."
  (interactive)
  (my/notes--goto-sibling -1))

(defun my/notes-jump-to-browser ()
  "Open the Topics browser at this note's own subsection."
  (interactive)
  (if (not (my/notes--file-under-roam-p buffer-file-name))
      (message "Not inside a roam note")
    (my/notes-browser-open (my/notes--file-relative-components buffer-file-name))))

(global-set-key (kbd "C-c n n") #'my/notes-next-sibling)
(global-set-key (kbd "C-c n p") #'my/notes-prev-sibling)
(global-set-key (kbd "C-c n u") #'my/notes-jump-to-browser)

(provide 'init-notes-desk)
;;; init-notes-desk.el ends here
