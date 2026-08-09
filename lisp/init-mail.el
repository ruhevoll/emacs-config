;;; init-mail.el --- Mail desk (school + Outlook) -*- lexical-binding: t; -*-

;;; Commentary:
;; Anthropic-styled mail command center on top of mbsync + mu + mu4e + msmtp.
;;
;;   SPC o m     open desk
;;   1/2/3       school / outlook / all
;;   i u f t     inbox / unread / flagged / sent
;;   / or s      search (mu query; plain words ok)
;;   j/k RET     move / open
;;   c r a F     compose / reply / reply-all / forward
;;   U           sync     A/O auth school/outlook
;;   ?           help
;;
;; Compose buffer: type with i (evil), send with C-c C-c, cancel C-c C-k.

;;; Code:

(require 'cl-lib)
(require 'seq)
(require 'subr-x)
(require 'json)

;; ---------------------------------------------------------------------
;; Paths / config
;; ---------------------------------------------------------------------

(defconst my/mail-buffer-name "*mail*")

(defconst my/mail-config-dir
  (expand-file-name "mail" (or (getenv "XDG_CONFIG_HOME")
                               (expand-file-name ".config" (getenv "HOME")))))

(defconst my/mail-bin-dir
  (expand-file-name "mail/bin" user-emacs-directory))

(defconst my/mail-oauth2
  (expand-file-name "oauth2" my/mail-bin-dir))

(defconst my/mail-maildir
  (expand-file-name "mail" (getenv "HOME")))

(defcustom my/mail-school-address nil
  "School Gmail address.  Nil → ~/.config/mail/account."
  :type '(choice (const nil) string) :group 'my-mail)

(defcustom my/mail-outlook-address nil
  "Outlook address.  Nil → account file."
  :type '(choice (const nil) string) :group 'my-mail)

(defcustom my/mail-full-name user-full-name
  "Display name for From:."
  :type 'string :group 'my-mail)

(defcustom my/mail-update-seconds 300
  "mu4e auto-sync interval (seconds).  0 disables."
  :type 'integer :group 'my-mail)

(defcustom my/mail-list-limit 28
  "Max rows shown on the desk list."
  :type 'integer :group 'my-mail)

(defvar my/mail--account 'school
  "Account filter: school | outlook | all.")

(defvar my/mail--view 'inbox
  "List view: inbox | unread | flagged | sent | search.")

(defvar my/mail--query nil
  "Active search query string when view is search.")

(defvar my/mail--status "idle")
(defvar my/mail--selected 0)
(defvar my/mail--rows nil
  "Current list rows (plists).")
(defvar my/mail--total nil
  "Total match count for current view (may exceed list limit).")
(defvar my/mail--last-sync nil)
(defvar my/mail--width 80)
(defvar my/mail--list-start nil
  "Buffer position of first list row (for selection redraw).")

;; ---------------------------------------------------------------------
;; Faces
;; ---------------------------------------------------------------------

(defface my/mail-header '((t :inherit bold :height 1.2))
  "Title.")
(defface my/mail-muted '((t :foreground "#8A8778"))
  "Secondary.")
(defface my/mail-chip-on '((t :foreground "#D97757" :weight bold))
  "Active chip.")
(defface my/mail-chip-off '((t :foreground "#8A8778"))
  "Inactive chip.")
(defface my/mail-unread '((t :foreground "#FAFAF7" :weight bold))
  "Unread subject.")
(defface my/mail-read '((t :foreground "#C2C0B6"))
  "Read subject.")
(defface my/mail-from '((t :foreground "#6A9BC3"))
  "From.")
(defface my/mail-date '((t :foreground "#8A8778"))
  "Date.")
(defface my/mail-section '((t :foreground "#D97757" :weight bold))
  "Section.")
(defface my/mail-ok '((t :foreground "#7B9E77"))
  "OK.")
(defface my/mail-warn '((t :foreground "#D4A857" :weight bold))
  "Warn.")
(defface my/mail-flag '((t :foreground "#D4A857"))
  "Flag glyph.")
(defface my/mail-help '((t :foreground "#C2C0B6"))
  "Help text.")

;; ---------------------------------------------------------------------
;; Account / paths
;; ---------------------------------------------------------------------

(defun my/mail--read-account-file ()
  (let ((path (expand-file-name "account" my/mail-config-dir))
        (out nil))
    (when (file-readable-p path)
      (with-temp-buffer
        (insert-file-contents path)
        (goto-char (point-min))
        (while (re-search-forward "^\\([a-zA-Z0-9_]+\\)=\\(.*\\)$" nil t)
          (push (cons (intern (match-string 1))
                      (string-trim (match-string 2)))
                out))))
    out))

(defun my/mail--nonempty (s)
  (and s (stringp s) (not (string-empty-p s)) s))

(defun my/mail-school-address ()
  (or (my/mail--nonempty my/mail-school-address)
      (my/mail--nonempty (alist-get 'school_email (my/mail--read-account-file)))
      (my/mail--nonempty (alist-get 'school (my/mail--read-account-file)))
      (ignore-errors
        (my/mail--nonempty
         (string-trim
          (shell-command-to-string
           (format "%s email school 2>/dev/null"
                   (shell-quote-argument my/mail-oauth2))))))))

(defun my/mail-outlook-address ()
  (or (my/mail--nonempty my/mail-outlook-address)
      (my/mail--nonempty (alist-get 'outlook_email (my/mail--read-account-file)))
      (my/mail--nonempty (alist-get 'outlook (my/mail--read-account-file)))
      (my/mail--nonempty (alist-get 'email (my/mail--read-account-file)))
      (ignore-errors
        (my/mail--nonempty
         (string-trim
          (shell-command-to-string
           (format "%s email outlook 2>/dev/null"
                   (shell-quote-argument my/mail-oauth2))))))))

(defun my/mail-display-name ()
  (or (my/mail--nonempty (alist-get 'name (my/mail--read-account-file)))
      (my/mail--nonempty (alist-get 'school_name (my/mail--read-account-file)))
      my/mail-full-name user-full-name "me"))

(defun my/mail-address ()
  (or (my/mail-school-address) (my/mail-outlook-address)))

(defun my/mail--mbsyncrc ()
  (expand-file-name "mbsyncrc" my/mail-config-dir))

(defun my/mail--token-file (account)
  (expand-file-name (format "oauth/%s.json" account) my/mail-config-dir))

(defun my/mail--oauth-status (account)
  (cond
   ((not (file-executable-p my/mail-oauth2))
    (cons 'missing "oauth2 missing"))
   ((not (file-readable-p (my/mail--token-file account)))
    (cons 'need-auth "press A to auth"))
   (t
    (if (eql 0 (call-process my/mail-oauth2 nil nil nil
                             "status" (symbol-name account)))
        (cons 'ok "ok")
      (cons 'bad "re-auth")))))

(defun my/mail--google-client-ready-p ()
  (file-readable-p
   (expand-file-name "google-client.json" my/mail-config-dir)))

(defun my/mail--mu-ready-p ()
  (and (executable-find "mu")
       (or (file-directory-p
            (expand-file-name "xapian"
                              (expand-file-name "mu"
                                                (expand-file-name ".cache"
                                                                  (getenv "HOME")))))
           (eql 0 (call-process "mu" nil nil nil "info")))))

(defun my/mail--msmtp-program ()
  (or (executable-find "msmtp")
      (let ((p (expand-file-name "~/.local/bin/msmtp")))
        (and (file-executable-p p) p))))

(defun my/mail--setup-hints ()
  (let ((email (or (my/mail-school-address) "netid@stonybrook.edu")))
    (list
     (format "1. school_email=%s in ~/.config/mail/account" email)
     "2. ~/.emacs.d/mail/bin/install-mail-config"
     "3. ~/.config/mail/google-client.json (Desktop OAuth client)"
     (format "4. oauth2 authorize school %s" email)
     "5. mbsync school && mu init … && mu index"
     "See mail/README.md")))

;; ---------------------------------------------------------------------
;; Queries
;; ---------------------------------------------------------------------

(defun my/mail--account-clause ()
  (pcase my/mail--account
    ('school "maildir:/school")
    ('outlook "maildir:/outlook")
    (_ nil)))

(defun my/mail--and-account (q)
  (let ((acc (my/mail--account-clause)))
    (if acc (format "(%s) AND (%s)" acc q) q)))

(defun my/mail--view-query ()
  "mu find query for current view + account."
  (pcase my/mail--view
    ('inbox
     (pcase my/mail--account
       ('school "maildir:/school/INBOX")
       ('outlook "maildir:/outlook/INBOX")
       (_ "(maildir:/school/INBOX OR maildir:/outlook/INBOX)")))
    ('unread (my/mail--and-account "flag:unread"))
    ('flagged (my/mail--and-account "flag:flagged"))
    ('sent
     (pcase my/mail--account
       ('school "maildir:\"/school/[Gmail].Sent Mail\"")
       ('outlook "maildir:\"/outlook/Sent Items\"")
       (_ "(maildir:\"/school/[Gmail].Sent Mail\" OR maildir:\"/outlook/Sent Items\")")))
    ('search
     (let ((q (or my/mail--query "")))
       (if (string-empty-p q)
           (my/mail--view-query-fallback)
         ;; Bare words → subject/body/from search; full mu syntax also works.
         (if (string-match-p ":" q)
             (my/mail--and-account q)
           (my/mail--and-account
            (format "(subject:%s OR body:%s OR from:%s OR to:%s)"
                    q q q q))))))
    (_ (my/mail--and-account "flag:unread"))))

(defun my/mail--view-query-fallback ()
  (my/mail--and-account "flag:unread"))

(defun my/mail--view-label ()
  (pcase my/mail--view
    ('inbox "Inbox")
    ('unread "Unread")
    ('flagged "Flagged")
    ('sent "Sent")
    ('search (format "Search: %s" (or my/mail--query "")))
    (_ "Mail")))

(defun my/mail--sync-channels ()
  (pcase my/mail--account
    ('school (list "school"))
    ('outlook (list "outlook"))
    (_
     (let (ch)
       (when (my/mail-school-address) (push "school" ch))
       (when (my/mail-outlook-address) (push "outlook" ch))
       (or (nreverse ch) (list "school"))))))

;; ---------------------------------------------------------------------
;; mu4e + send
;; ---------------------------------------------------------------------

(defun my/mail--ensure-mu4e ()
  (unless (featurep 'mu4e)
    (add-to-list 'load-path "/usr/share/emacs/site-lisp/mu4e")
    (require 'mu4e nil t)))

(defun my/mail--setup-sendmail (account)
  (let ((prog (my/mail--msmtp-program)))
    (unless prog
      (user-error "msmtp not found (~/.local/bin/msmtp)"))
    (setq send-mail-function 'sendmail-send-it
          message-send-mail-function 'message-send-mail-with-sendmail
          sendmail-program prog
          message-sendmail-extra-arguments
          (list "--read-envelope-from" (format "--account=%s" account))
          message-sendmail-f-is-evil t
          message-sendmail-envelope-from 'header)))

(defun my/mail--configure-mu4e ()
  (my/mail--ensure-mu4e)
  (unless (featurep 'mu4e)
    (user-error "mu4e not found"))
  (let ((local-bin (expand-file-name "~/.local/bin")))
    (when (file-directory-p local-bin)
      (add-to-list 'exec-path local-bin)
      (setenv "PATH" (concat local-bin path-separator (getenv "PATH")))))
  (let* ((school (my/mail-school-address))
         (outlook (my/mail-outlook-address))
         (name (my/mail-display-name))
         (rc (my/mail--mbsyncrc))
         (channels (mapconcat #'identity (my/mail--sync-channels) " "))
         (msmtp (my/mail--msmtp-program))
         (ctxs nil))
    (setq mail-user-agent 'mu4e-user-agent
          user-full-name name
          message-kill-buffer-on-exit t
          mu4e-maildir my/mail-maildir
          mu4e-change-filenames-when-moving t
          mu4e-update-interval (and (> my/mail-update-seconds 0)
                                    my/mail-update-seconds)
          mu4e-get-mail-command
          (if (file-readable-p rc)
              (format "mbsync -c %s %s" (shell-quote-argument rc) channels)
            (format "mbsync %s" channels))
          mu4e-compose-format-flowed t
          mu4e-headers-date-format "%b %-d %H:%M"
          mu4e-headers-fields
          '((:human-date . 12)
            (:flags . 6)
            (:from-or-to . 22)
            (:subject . nil))
          mu4e-view-show-addresses t
          mu4e-context-policy 'pick-first
          mu4e-compose-context-policy 'ask-if-none
          mu4e-confirm-quit nil
          mu4e-use-fancy-chars t
          mu4e-sent-messages-behavior 'sent
          message-citation-line-function #'message-insert-formatted-citation-line
          message-citation-line-format "On %Y-%m-%d at %R, %f wrote:\n"
          mu4e-bookmarks
          `((:name "Unread" :query "flag:unread" :key ?u)
            (:name "School inbox" :query "maildir:/school/INBOX" :key ?i)
            (:name "Today" :query "date:today..now" :key ?t)
            (:name "Flagged" :query "flag:flagged" :key ?f)
            (:name "School" :query "maildir:/school" :key ?s)
            (:name "Outlook" :query "maildir:/outlook" :key ?o)))
    (when school
      (push
       (make-mu4e-context
        :name "School"
        :vars
        `((user-mail-address . ,school)
          (user-full-name . ,name)
          (mu4e-sent-folder . "/school/[Gmail].Sent Mail")
          (mu4e-drafts-folder . "/school/[Gmail].Drafts")
          (mu4e-trash-folder . "/school/[Gmail].Trash")
          (mu4e-refile-folder . "/school/[Gmail].All Mail"))
        :enter-func (lambda () (my/mail--setup-sendmail "school"))
        :match-func
        (lambda (msg)
          (when msg
            (string-prefix-p "/school" (mu4e-message-field msg :maildir)))))
       ctxs))
    (when outlook
      (push
       (make-mu4e-context
        :name "Outlook"
        :vars
        `((user-mail-address . ,outlook)
          (user-full-name . ,name)
          (mu4e-sent-folder . "/outlook/Sent Items")
          (mu4e-drafts-folder . "/outlook/Drafts")
          (mu4e-trash-folder . "/outlook/Deleted Items")
          (mu4e-refile-folder . "/outlook/Archive"))
        :enter-func (lambda () (my/mail--setup-sendmail "outlook"))
        :match-func
        (lambda (msg)
          (when msg
            (string-prefix-p "/outlook" (mu4e-message-field msg :maildir)))))
       ctxs))
    (setq mu4e-contexts (nreverse ctxs))
    (when school
      (setq user-mail-address school
            mu4e-sent-folder "/school/[Gmail].Sent Mail"
            mu4e-drafts-folder "/school/[Gmail].Drafts"
            mu4e-trash-folder "/school/[Gmail].Trash"
            mu4e-refile-folder "/school/[Gmail].All Mail"))
    (if msmtp
        (my/mail--setup-sendmail (if school "school" "outlook"))
      (message "mail: msmtp not found"))
    (my/mail--theme-mu4e)
    (my/mail--setup-mu4e-keys)
    t))

(defun my/mail--theme-mu4e ()
  (custom-set-faces
   '(mu4e-header-highlight-face ((t (:inherit hl-line :weight bold))))
   '(mu4e-unread-face ((t (:foreground "#D97757" :weight bold))))
   '(mu4e-flagged-face ((t (:foreground "#D4A857" :weight bold))))
   '(mu4e-replied-face ((t (:foreground "#8A8778"))))
   '(mu4e-header-key-face ((t (:foreground "#D97757" :weight bold))))
   '(mu4e-title-face ((t (:foreground "#D97757" :weight bold))))
   '(mu4e-highlight-face ((t (:foreground "#D97757" :weight bold))))
   '(mu4e-link-face ((t (:foreground "#6A9BC3" :underline t))))
   '(mu4e-header-marks-face ((t (:foreground "#D4A857"))))
   '(mu4e-view-body-face ((t (:inherit default))))))

(defun my/mail--setup-mu4e-keys ()
  "Evil-friendly keys in mu4e headers/view."
  (when (fboundp 'evil-define-key)
    (with-eval-after-load 'mu4e-headers
      (evil-define-key '(normal motion) mu4e-headers-mode-map
        (kbd "j") #'mu4e-headers-next
        (kbd "k") #'mu4e-headers-prev
        (kbd "RET") #'mu4e-headers-view-message
        (kbd "q") #'mu4e-quit
        (kbd "c") #'my/mail-compose
        (kbd "r") #'mu4e-compose-reply
        (kbd "R") #'mu4e-compose-reply ;; reply; shift for variety
        (kbd "/") #'mu4e-search
        (kbd "s") #'mu4e-search
        (kbd "U") #'my/mail-sync
        (kbd "g") #'mu4e-search-rerun
        (kbd "b") #'my/mail-open
        (kbd "d") #'mu4e-headers-mark-for-trash
        (kbd "u") #'mu4e-headers-mark-for-unread
        (kbd "x") #'mu4e-mark-execute-all))
    (with-eval-after-load 'mu4e-view
      (evil-define-key '(normal motion) mu4e-view-mode-map
        (kbd "q") #'mu4e-view-quit
        (kbd "r") #'mu4e-compose-reply
        (kbd "a") #'mu4e-compose-wide-reply
        (kbd "F") #'mu4e-compose-forward
        (kbd "c") #'my/mail-compose
        (kbd "b") #'my/mail-open
        (kbd "j") #'mu4e-view-headers-next
        (kbd "k") #'mu4e-view-headers-prev
        (kbd "U") #'my/mail-sync))))

;; ---------------------------------------------------------------------
;; mu find
;; ---------------------------------------------------------------------

(defun my/mail--mu-find-json (query &optional maxnum)
  (if (not (executable-find "mu"))
      (progn (setq my/mail--status "mu missing") nil)
    (let* ((maxnum (or maxnum my/mail-list-limit))
           (args (list "find" query
                       "--sortfield=date" "--reverse"
                       (format "--maxnum=%d" maxnum)
                       ;; json2 uses plain keys (subject, from); json uses :subject
                       "--format=json2"))
           (buf (generate-new-buffer " *mu-find*"))
           rows reversed)
      (unwind-protect
          (when (eql 0 (apply #'call-process "mu" nil buf nil args))
            (with-current-buffer buf
              (goto-char (point-min))
              (condition-case nil
                  (let ((data (json-parse-buffer :object-type 'alist
                                                 :array-type 'list
                                                 :null-object nil
                                                 :false-object nil)))
                    (setq rows
                          (mapcar #'my/mail--json-row
                                  (if (and (listp data)
                                           (or (null data) (consp (car data))))
                                      data
                                    (list data)))
                          reversed nil))
                (error
                 (goto-char (point-min))
                 (while (not (eobp))
                   (condition-case nil
                       (let ((obj (json-parse-buffer :object-type 'alist
                                                     :array-type 'list
                                                     :null-object nil
                                                     :false-object nil)))
                         (push (my/mail--json-row obj) rows)
                         (setq reversed t))
                     (error (forward-line 1))))))))
        (when (buffer-live-p buf) (kill-buffer buf)))
      (setq rows (delq nil rows))
      (if reversed (nreverse rows) rows))))

(defun my/mail--jget (obj &rest keys)
  "Get first matching KEY from OBJ (string or symbol alist keys).
Also tries colon-prefixed keys used by mu --format=json."
  (cl-loop for k in keys
           for s = (if (symbolp k) (symbol-name k) k)
           for variants = (list s (intern s) (concat ":" s) (intern (concat ":" s)))
           thereis (cl-loop for v in variants
                            thereis (cond
                                     ((and (symbolp v) (assq v obj)) (cdr (assq v obj)))
                                     ((stringp v)
                                      (alist-get v obj nil nil #'equal))
                                     (t nil)))))

(defun my/mail--json-row (obj)
  (let* ((flags (my/mail--jget obj "flags"))
         (flag-list (cond
                     ((listp flags) flags)
                     ((vectorp flags) (append flags nil))
                     ((stringp flags) (split-string flags "[, ]" t))
                     (t nil)))
         (seen (or (member "seen" flag-list)
                   (member 'seen flag-list)
                   (member "S" flag-list)))
         (unix (or (my/mail--jget obj "date-unix")
                   (my/mail--jget obj "date_unix"))))
    (list :subject (or (my/mail--jget obj "subject") "(no subject)")
          :from (my/mail--format-from obj)
          :date (my/mail--format-date obj unix)
          :path (my/mail--jget obj "path")
          :msgid (my/mail--jget obj "message-id" "message_id")
          :maildir (my/mail--jget obj "maildir")
          :flags flag-list
          :unread (not seen)
          :flagged (or (member "flagged" flag-list)
                       (member 'flagged flag-list)
                       (member "F" flag-list)))))

(defun my/mail--format-from (obj)
  (let ((from (my/mail--jget obj "from")))
    (cond
     ((and (listp from) (listp (car from)))
      (let ((cell (car from)))
        (or (my/mail--jget cell "name")
            (my/mail--jget cell "email")
            "?")))
     ((stringp from) from)
     (t "?"))))

(defun my/mail--format-date (obj &optional unix)
  (let* ((sec (or unix
                  (let ((d (my/mail--jget obj "date")))
                    (cond
                     ((numberp d) d)
                     ((and (listp d) (my/mail--jget d "sec"))
                      (my/mail--jget d "sec"))
                     ;; mu high/low pair [high low micro]
                     ((and (listp d) (= (length d) 3) (numberp (car d)))
                      (+ (* (float (nth 0 d)) 65536.0) (nth 1 d)))
                     (t nil))))))
    (if (not sec) ""
      (let* ((tt (seconds-to-time sec))
             (now (current-time))
             (days (/ (float-time (time-subtract now tt)) 86400.0)))
        (cond
         ((< days 1) (format-time-string "%-I:%M %p" tt))
         ((< days 7) (format-time-string "%a %-I:%M %p" tt))
         (t (format-time-string "%b %-d" tt)))))))

(defun my/mail--count (query)
  (or (ignore-errors
        (string-to-number
         (string-trim
          (shell-command-to-string
           (format "mu find %s --format=plain --fields=i 2>/dev/null | wc -l"
                   (shell-quote-argument query))))))
      0))

(defun my/mail--refresh-list (&optional keep-selection)
  "Reload `my/mail--rows' for current view."
  (cond
   ((not (executable-find "mu"))
    (setq my/mail--rows nil my/mail--total 0 my/mail--status "mu missing"))
   ((not (my/mail--mu-ready-p))
    (setq my/mail--rows nil my/mail--total 0
          my/mail--status "mu not initialized"))
   (t
    (let* ((q (my/mail--view-query))
           (rows (ignore-errors (my/mail--mu-find-json q my/mail-list-limit)))
           (total (my/mail--count q))
           (sel my/mail--selected))
      (setq my/mail--rows (or rows nil)
            my/mail--total total
            my/mail--status "ready")
      (unless keep-selection
        (setq my/mail--selected 0))
      (when (and my/mail--rows keep-selection)
        (setq my/mail--selected
              (max 0 (min sel (1- (length my/mail--rows))))))))))

;; ---------------------------------------------------------------------
;; Sync / auth
;; ---------------------------------------------------------------------

(defun my/mail-sync (&optional interactive)
  "Async mbsync + mu index."
  (interactive "p")
  (let ((rc (my/mail--mbsyncrc))
        (channels (my/mail--sync-channels)))
    (unless (file-readable-p rc)
      (user-error "No mbsyncrc — run install-mail-config"))
    (setq my/mail--status "syncing…")
    (when interactive (my/mail-open))
    (let ((buf (get-buffer-create " *mbsync*")))
      (with-current-buffer buf (erase-buffer))
      (make-process
       :name "mbsync-mail"
       :buffer buf
       :command (append (list "mbsync" "-c" rc) channels)
       :sentinel
       (lambda (proc _ev)
         (when (memq (process-status proc) '(exit signal))
           (if (eql (process-exit-status proc) 0)
               (progn
                 (call-process "mu" nil nil nil "index")
                 (setq my/mail--last-sync (current-time)
                       my/mail--status "ready")
                 (run-at-time
                  0 nil
                  (lambda ()
                    (when (get-buffer-window my/mail-buffer-name)
                      (my/mail-open))
                    (message "Mail synced (%s)"
                             (mapconcat #'identity channels " ")))))
             (setq my/mail--status "sync error — *mbsync*")
             (run-at-time
              0 nil
              (lambda ()
                (when (get-buffer-window my/mail-buffer-name)
                  (my/mail-open))
                (message "Mail sync failed — see *mbsync*"))))))))))

(defun my/mail-authorize (&optional account)
  (interactive)
  (let* ((account (or account
                      (if (eq my/mail--account 'outlook) "outlook" "school")))
         (email (if (string= account "outlook")
                    (my/mail-outlook-address)
                  (my/mail-school-address)))
         (cmd (list my/mail-oauth2 "authorize" account)))
    (when (and (string= account "school")
               (not (my/mail--google-client-ready-p)))
      (user-error "Missing google-client.json — see mail/README.md"))
    (when email (setq cmd (append cmd (list email))))
    (let ((buf (get-buffer-create "*mail-oauth*")))
      (with-current-buffer buf
        (erase-buffer)
        (insert (format "Authorizing %s…\n" account)))
      (display-buffer buf)
      (let ((proc (apply #'start-process "mail-oauth" buf cmd)))
        (set-process-sentinel
         proc
         (lambda (_p _e)
           (message "OAuth finished — check *mail-oauth*; press U to sync")))))))

(defun my/mail-authorize-school ()
  (interactive) (my/mail-authorize "school"))
(defun my/mail-authorize-outlook ()
  (interactive) (my/mail-authorize "outlook"))

;; ---------------------------------------------------------------------
;; Desk rendering
;; ---------------------------------------------------------------------

(defun my/mail--section-rule (title width)
  (let* ((pad (max 2 (- width (length title) 4)))
         (left (/ pad 2))
         (right (- pad left)))
    (propertize
     (concat (make-string left ?─) "  " title "  " (make-string right ?─))
     'face 'my/mail-section)))

(defun my/mail--chip (label on)
  (propertize (format " %s " label)
              'face (if on 'my/mail-chip-on 'my/mail-chip-off)))

(defun my/mail--compute-width ()
  (setq my/mail--width
        (max 64 (min 110 (- (window-body-width) 2)))))

(defun my/mail--insert-header ()
  (let* ((school (my/mail-school-address))
         (outlook (my/mail-outlook-address))
         (sch (my/mail--oauth-status 'school))
         (out (and outlook (my/mail--oauth-status 'outlook)))
         (msmtp (my/mail--msmtp-program)))
    (insert (propertize
             (format "Mail  ·  %s  ·  %s"
                     (my/mail--view-label)
                     (if (numberp my/mail--total)
                         (format "%d shown / %d"
                                 (length my/mail--rows)
                                 my/mail--total)
                       "—"))
             'face 'my/mail-header)
            "\n")
    (insert (propertize
             (format "  %s  ·  oauth %s  ·  send %s  ·  %s%s"
                     (or school "school?")
                     (cdr sch)
                     (if msmtp "ready" "no msmtp")
                     my/mail--status
                     (if my/mail--last-sync
                         (format "  ·  synced %s"
                                 (format-time-string "%-I:%M %p"
                                                     my/mail--last-sync))
                       ""))
             'face (if (eq (car sch) 'ok) 'my/mail-muted 'my/mail-warn))
            "\n")
    (when outlook
      (insert (propertize
               (format "  %s  ·  oauth %s"
                       outlook (cdr out))
               'face 'my/mail-muted)
              "\n"))
    (insert "\n")
    ;; Account row
    (insert (propertize "  account  " 'face 'my/mail-muted)
            (my/mail--chip "School" (eq my/mail--account 'school))
            (my/mail--chip "Outlook" (eq my/mail--account 'outlook))
            (my/mail--chip "All" (eq my/mail--account 'all))
            (propertize "   1 2 3" 'face 'my/mail-muted)
            "\n")
    ;; Folder row
    (insert (propertize "  folder   " 'face 'my/mail-muted)
            (my/mail--chip "Inbox" (eq my/mail--view 'inbox))
            (my/mail--chip "Unread" (eq my/mail--view 'unread))
            (my/mail--chip "Flagged" (eq my/mail--view 'flagged))
            (my/mail--chip "Sent" (eq my/mail--view 'sent))
            (my/mail--chip "Search" (eq my/mail--view 'search))
            (propertize "   i u f t /" 'face 'my/mail-muted)
            "\n")
    (insert (propertize
             "  j/k move  RET open  c compose  R reply  / search  U sync  ? help  q quit"
             'face 'my/mail-muted)
            "\n\n")))

(defun my/mail--row-unread-p (row)
  (plist-get row :unread))

(defun my/mail--insert-list ()
  (insert (my/mail--section-rule
           (format "%s" (my/mail--view-label))
           my/mail--width)
          "\n")
  (setq my/mail--list-start (point))
  (cond
   ((null my/mail--rows)
    (if (my/mail--mu-ready-p)
        (insert (propertize "  Nothing here.  Try another folder, / to search, or U to sync.\n"
                            'face 'my/mail-muted))
      (insert (propertize "  Mail not ready yet.\n\n" 'face 'my/mail-muted))
      (dolist (ln (my/mail--setup-hints))
        (insert (propertize (concat "  " ln "\n") 'face 'my/mail-muted)))))
   (t
    (let* ((i 0)
           (from-w 20)
           (date-w 12)
           (subj-w (max 24 (- my/mail--width from-w date-w 10))))
      (dolist (row my/mail--rows)
        (let* ((sel (= i my/mail--selected))
               (unread (my/mail--row-unread-p row))
               (flagged (plist-get row :flagged))
               (mark (cond (sel "▸") (unread "●") (t " ")))
               (flag (if flagged "★" " "))
               (from (truncate-string-to-width
                      (or (plist-get row :from) "?") from-w 0 ?\s t))
               (subj (truncate-string-to-width
                      (or (plist-get row :subject) "(no subject)")
                      subj-w 0 nil t))
               (date (truncate-string-to-width
                      (or (plist-get row :date) "") date-w 0 ?\s t))
               (subj-face (cond (sel 'my/mail-chip-on)
                                (unread 'my/mail-unread)
                                (t 'my/mail-read)))
               (line
                (concat
                 (propertize (format "%s%s " mark flag)
                             'face (if flagged 'my/mail-flag
                                     (if sel 'my/mail-chip-on 'my/mail-muted)))
                 (propertize from 'face 'my/mail-from)
                 "  "
                 (propertize subj 'face subj-face)
                 "  "
                 (propertize date 'face 'my/mail-date)
                 "\n")))
          (insert (propertize line 'my/mail-idx i))
          (setq i (1+ i)))))
    (when (and (numberp my/mail--total)
               (> my/mail--total (length my/mail--rows)))
      (insert (propertize
               (format "\n  … +%d more  ·  press o for full mu4e results\n"
                       (- my/mail--total (length my/mail--rows)))
               'face 'my/mail-muted))))))

(defun my/mail-open (&optional keep-selection)
  "Open or rebuild the mail desk."
  (interactive)
  (my/mail--refresh-list keep-selection)
  (let ((buf (get-buffer-create my/mail-buffer-name))
        (win (or (get-buffer-window my/mail-buffer-name) (selected-window))))
    (with-selected-window win
      (with-current-buffer buf
        (let ((inhibit-read-only t))
          (my/mail--compute-width)
          (erase-buffer)
          (my/mail--insert-header)
          (my/mail--insert-list)
          (my/mail-mode)
          (goto-char (or my/mail--list-start (point-min)))
          (when (and my/mail--rows my/mail--list-start)
            (goto-char my/mail--list-start)
            (forward-line my/mail--selected))))
      (switch-to-buffer buf))))

;; ---------------------------------------------------------------------
;; Navigation / actions
;; ---------------------------------------------------------------------

(defun my/mail-set-account (account)
  (interactive)
  (setq my/mail--account account my/mail--selected 0)
  (my/mail-open))

(defun my/mail-account-school () (interactive) (my/mail-set-account 'school))
(defun my/mail-account-outlook () (interactive) (my/mail-set-account 'outlook))
(defun my/mail-account-all () (interactive) (my/mail-set-account 'all))

(defun my/mail-set-view (view &optional query)
  (setq my/mail--view view
        my/mail--query query
        my/mail--selected 0)
  (my/mail-open))

(defun my/mail-view-inbox () (interactive) (my/mail-set-view 'inbox))
(defun my/mail-view-unread () (interactive) (my/mail-set-view 'unread))
(defun my/mail-view-flagged () (interactive) (my/mail-set-view 'flagged))
(defun my/mail-view-sent () (interactive) (my/mail-set-view 'sent))

(defun my/mail-search ()
  "Prompt for a search and show results on the desk.
Plain words search subject/body/from/to.  Full mu syntax works too
(e.g. from:alice date:1w..now flag:unread)."
  (interactive)
  (let ((q (read-string "Search mail: " (or my/mail--query ""))))
    (when (and q (not (string-empty-p (string-trim q))))
      (my/mail-set-view 'search (string-trim q)))))

(defun my/mail-next ()
  (interactive)
  (let ((n (length my/mail--rows)))
    (when (> n 0)
      (setq my/mail--selected (mod (1+ my/mail--selected) n))
      (my/mail-open t))))

(defun my/mail-prev ()
  (interactive)
  (let ((n (length my/mail--rows)))
    (when (> n 0)
      (setq my/mail--selected (mod (1- my/mail--selected) n))
      (my/mail-open t))))

(defun my/mail--selected-row ()
  (nth my/mail--selected my/mail--rows))

(defun my/mail-open-selected ()
  "Open selected message in mu4e view."
  (interactive)
  (let* ((row (my/mail--selected-row))
         (msgid (and row (plist-get row :msgid))))
    (my/mail--configure-mu4e)
    (cond
     ((and msgid (not (string-empty-p msgid)))
      (require 'mu4e-view nil t)
      (if (fboundp 'mu4e-view-message-with-message-id)
          (mu4e-view-message-with-message-id msgid)
        (mu4e-search (format "msgid:%s" msgid))))
     (row
      (mu4e-search (my/mail--view-query)))
     (t (message "Nothing selected")))))

(defun my/mail-open-in-mu4e ()
  "Open current desk query in full mu4e headers (more results, marks)."
  (interactive)
  (my/mail--configure-mu4e)
  (mu4e-search (my/mail--view-query)))

(defun my/mail-compose ()
  (interactive)
  (my/mail--configure-mu4e)
  (unless (my/mail--msmtp-program)
    (user-error "msmtp missing — cannot send"))
  (mu4e-compose-new)
  (message "Compose: i to type · C-c C-c send · C-c C-k cancel"))

(defun my/mail-reply ()
  (interactive)
  (my/mail--configure-mu4e)
  (let* ((row (my/mail--selected-row))
         (msgid (and row (plist-get row :msgid))))
    (cond
     ((and msgid (fboundp 'mu4e-view-message-with-message-id))
      (mu4e-view-message-with-message-id msgid)
      (run-at-time 0.15 nil #'mu4e-compose-reply))
     (t
      (my/mail-open-in-mu4e)
      (message "Open a message, then press r to reply")))))

(defun my/mail-reply-all ()
  (interactive)
  (my/mail--configure-mu4e)
  (let* ((row (my/mail--selected-row))
         (msgid (and row (plist-get row :msgid))))
    (if (and msgid (fboundp 'mu4e-view-message-with-message-id))
        (progn
          (mu4e-view-message-with-message-id msgid)
          (run-at-time 0.15 nil #'mu4e-compose-wide-reply))
      (message "Select a message first"))))

(defun my/mail-forward ()
  (interactive)
  (my/mail--configure-mu4e)
  (let* ((row (my/mail--selected-row))
         (msgid (and row (plist-get row :msgid))))
    (if (and msgid (fboundp 'mu4e-view-message-with-message-id))
        (progn
          (mu4e-view-message-with-message-id msgid)
          (run-at-time 0.15 nil #'mu4e-compose-forward))
      (message "Select a message first"))))

(defun my/mail-help ()
  (interactive)
  (with-help-window "*mail-help*"
    (princ "Mail desk keys

Navigation
  1 / 2 / 3     School / Outlook / All accounts
  i u f t       Inbox / Unread / Flagged / Sent
  / or s        Search (words or mu query)
  j k   n p     Next / previous message
  RET           Open message
  o             Open this list in full mu4e
  b             Back to mail desk (from mu4e)
  g or r        Refresh desk
  q             Quit desk

Compose / send
  c             New message
  R             Reply (selected)
  F             Forward (selected)
  In compose:   i to type, C-c C-c send, C-c C-k cancel
  In message view: r reply, a reply-all, F forward

Sync / auth
  U             Sync mail (mbsync + index)
  S             Auth school (OAuth / Duo)
  O             Auth Outlook

mu4e headers/view (after RET or o)
  j k RET       Move / open
  r             Reply
  c             Compose
  /             New search
  d             Mark trash
  x             Execute marks
  b             Back to desk
  q             Close

Search tips
  meeting
  from:alice
  flag:unread date:1w..now
  subject:visa AND maildir:/school
")))

(define-derived-mode my/mail-mode special-mode "Mail"
  "Anthropic mail desk."
  (setq buffer-read-only t
        truncate-lines t
        cursor-type t)
  (display-line-numbers-mode -1)
  (hl-line-mode 1)
  (when (fboundp 'evil-define-key)
    (evil-define-key '(normal motion) my/mail-mode-map
      (kbd "1") #'my/mail-account-school
      (kbd "2") #'my/mail-account-outlook
      (kbd "3") #'my/mail-account-all
      (kbd "i") #'my/mail-view-inbox
      (kbd "u") #'my/mail-view-unread
      (kbd "f") #'my/mail-view-flagged
      (kbd "t") #'my/mail-view-sent
      (kbd "/") #'my/mail-search
      (kbd "s") #'my/mail-search
      (kbd "j") #'my/mail-next
      (kbd "k") #'my/mail-prev
      (kbd "n") #'my/mail-next
      (kbd "p") #'my/mail-prev
      (kbd "RET") #'my/mail-open-selected
      (kbd "o") #'my/mail-open-in-mu4e
      (kbd "c") #'my/mail-compose
      (kbd "R") #'my/mail-reply
      (kbd "F") #'my/mail-forward
      (kbd "U") #'my/mail-sync
      (kbd "S") #'my/mail-authorize-school
      (kbd "O") #'my/mail-authorize-outlook
      (kbd "g") #'my/mail-open
      (kbd "r") #'my/mail-open
      (kbd "?") #'my/mail-help
      (kbd "q") #'quit-window)))

(when (fboundp 'evil-define-key)
  (evil-define-key 'normal 'global (kbd "<leader>o m") #'my/mail-open))

(provide 'init-mail)
;;; init-mail.el ends here
