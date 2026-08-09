;;; init-nowplaying.el --- Native MPRIS "Now Playing" desk -*- lexical-binding: t; -*-

;;; Commentary:
;; A now-playing widget driven directly by MPRIS over D-Bus -- no
;; `playerctl' dependency. `busctl --user -j' gives clean JSON for both
;; property reads and control calls, so this reuses the same
;; `json-parse-buffer' pattern as init-weather.el / init-radar.el
;; instead of scraping `gdbus''s GVariant text format.
;;
;; Any MPRIS-compliant player works (Spotify, a Firefox/Chromium tab,
;; mpv, VLC, ...). Multiple players are auto-discovered; whichever is
;; actually playing wins focus, ties broken toward Spotify, then
;; toward whatever was focused last ([ / ] cycle manually).
;;
;; Album art (when a player exposes `mpris:artUrl') is fetched async
;; and cached on disk, the same shape as the radar module's
;; reflectivity PNG fetch.
;;
;; Polling is local IPC (a few ms), not a network call, so -- unlike
;; weather/radar -- it runs synchronously on a 1s timer rather than as
;; an async process with a sentinel. It deliberately does NOT push a
;; dashboard rebuild on every tick the way weather does on its rare
;; refreshes: the dashboard rebuild is an expensive full rescan
;; (org-agenda files, roam nodes, projects), and doing that every
;; second whenever the dashboard happens to be visible would be a
;; needless self-inflicted slowdown. The dashboard just reads whatever
;; `my/np-summary-string' says at the moment *it* redraws.

;;; Code:

(require 'cl-lib)
(require 'seq)
(require 'json)
(require 'nerd-icons nil t)

(defgroup my-media nil
  "Native MPRIS now-playing widget."
  :group 'applications)

(defconst my/np-buffer-name "*now-playing*")

(defcustom my/np-poll-seconds 1
  "How often to poll MPRIS for position/status, in seconds."
  :type 'integer :group 'my-media)

(defconst my/np-art-cache-dir
  (expand-file-name "now-playing-art" user-emacs-directory)
  "Directory of cached album-art images, keyed by art URL hash.")

;; ---------------------------------------------------------------------
;; State
;; ---------------------------------------------------------------------

(defvar my/np--player nil "Bus name of the focused MPRIS player, or nil.")
(defvar my/np--status "idle" "idle | ready | error:...")
(defvar my/np--playback-status nil "Playing | Paused | Stopped | nil.")
(defvar my/np--position-us 0)
(defvar my/np--meta nil
  "Plist: :trackid :title :artist :album :art-url :length-us.")
(defvar my/np--art-path nil "Local file path of the current track's art.")
(defvar my/np--art-token 0)
(defvar my/np--poll-timer nil)
(defvar my/np--width 46)

;; ---------------------------------------------------------------------
;; Faces
;; ---------------------------------------------------------------------

(defface my/np-header
  '((t :inherit dashboard-banner-logo-title))
  "Now-playing buffer title.")

(defface my/np-muted
  '((t :inherit dashboard-no-items-face))
  "Secondary now-playing text.")

(defface my/np-border
  '((t :inherit dashboard-card-border))
  "Box-drawing around the now-playing card.")

(defface my/np-title
  '((t :inherit default :weight bold))
  "Track title.")

(defface my/np-artist
  '((t :inherit link))
  "Track artist.")

(defface my/np-album
  '((t :inherit font-lock-comment-face :slant italic))
  "Track album.")

(defface my/np-progress
  '((t :inherit success))
  "Elapsed portion of the progress bar.")

(defface my/np-progress-empty
  '((t :inherit shadow))
  "Remaining portion of the progress bar.")

(defface my/np-status-playing
  '((t :inherit success :weight bold))
  "Playback-status glyph when playing.")

(defface my/np-status-paused
  '((t :inherit warning :weight bold))
  "Playback-status glyph when paused.")

;; ---------------------------------------------------------------------
;; D-Bus / MPRIS plumbing
;; ---------------------------------------------------------------------

(defun my/np--busctl (&rest args)
  "Run `busctl --user -j ARGS...' and return parsed JSON, or nil."
  (when (executable-find "busctl")
    (with-temp-buffer
      (let ((code (apply #'call-process "busctl" nil t nil "--user" "-j" args)))
        (when (eq code 0)
          (goto-char (point-min))
          (condition-case nil
              (json-parse-buffer :object-type 'hash-table :array-type 'list)
            (error nil)))))))

(defun my/np--unwrap-first (json)
  "Extract the first return value from a busctl -j reply JSON.
Handles both a bare-typed reply (e.g. ListNames -> `as') and a
variant-wrapped reply (a Properties.Get always returns `v')."
  (when (hash-table-p json)
    (let ((data (gethash "data" json)))
      (when (consp data)
        (let ((inner (car data)))
          (if (hash-table-p inner) (gethash "data" inner) inner))))))

(defun my/np--get-prop (dest path iface prop)
  "Read PROP on IFACE at PATH on DEST via org.freedesktop.DBus.Properties."
  (my/np--unwrap-first
   (my/np--busctl "call" dest path "org.freedesktop.DBus.Properties" "Get"
                  "ss" iface prop)))

(defun my/np--meta-field (meta-hash key)
  "Pull KEY out of a Metadata dict already unwrapped to a hash-table."
  (let ((v (and meta-hash (hash-table-p meta-hash) (gethash key meta-hash))))
    (if (hash-table-p v) (gethash "data" v) v)))

(defun my/np--call-method (bus method)
  "Invoke METHOD (no args) on the Player interface of BUS."
  (when (and bus (executable-find "busctl"))
    (call-process "busctl" nil nil nil "--user" "call" bus
                  "/org/mpris/MediaPlayer2" "org.mpris.MediaPlayer2.Player"
                  method)))

(defun my/np--list-players ()
  "MPRIS bus names currently on the session bus."
  (let ((names (my/np--unwrap-first
                (my/np--busctl "call" "org.freedesktop.DBus" "/org/freedesktop/DBus"
                               "org.freedesktop.DBus" "ListNames"))))
    (seq-filter (lambda (n) (string-prefix-p "org.mpris.MediaPlayer2." n))
                (or names ()))))

(defun my/np--player-status (bus)
  (my/np--get-prop bus "/org/mpris/MediaPlayer2" "org.mpris.MediaPlayer2.Player"
                    "PlaybackStatus"))

(defun my/np--player-identity (bus)
  (or (my/np--get-prop bus "/org/mpris/MediaPlayer2" "org.mpris.MediaPlayer2"
                        "Identity")
      bus))

(defun my/np--choose-player (players)
  "Pick the focused bus name out of PLAYERS.
Sticks with the currently focused player when it's still alive and
either playing or nothing else is; otherwise prefers whatever is
actively playing, then Spotify, then the first one found."
  (cond
   ((null players) nil)
   (t
    (let* ((statuses (mapcar (lambda (p) (cons p (my/np--player-status p))) players))
           (playing (seq-filter (lambda (c) (equal (cdr c) "Playing")) statuses)))
      (cond
       ((and my/np--player (member my/np--player players)
             (or (assoc my/np--player playing) (null playing)))
        my/np--player)
       (playing (car (car playing)))
       (t (or (seq-find (lambda (p) (string-match-p "spotify" p)) players)
              (car players))))))))

;; ---------------------------------------------------------------------
;; Album art
;; ---------------------------------------------------------------------

(defun my/np--art-cache-path (url)
  (expand-file-name (concat (secure-hash 'md5 url) ".img") my/np-art-cache-dir))

(defun my/np--maybe-fetch-art (url)
  "Populate `my/np--art-path' for URL, fetching async if it's remote."
  (setq my/np--art-path nil)
  (cond
   ((not (stringp url)) nil)
   ((string-prefix-p "file://" url)
    (setq my/np--art-path (string-remove-prefix "file://" url)))
   ((string-match-p "\\`https?://" url)
    (let ((path (my/np--art-cache-path url)))
      (if (file-exists-p path)
          (setq my/np--art-path path)
        (unless (file-directory-p my/np-art-cache-dir)
          (make-directory my/np-art-cache-dir t))
        (let ((tok (cl-incf my/np--art-token)))
          (make-process
           :name "np-art"
           :buffer nil
           :command (list "curl" "-sS" "--max-time" "10" "-o" path url)
           :sentinel
           (lambda (proc _ev)
             (when (and (eql (process-exit-status proc) 0)
                        (eql tok my/np--art-token)
                        (file-readable-p path))
               (setq my/np--art-path path)
               (run-at-time 0 nil #'my/np--render-if-visible))))))))))

;; ---------------------------------------------------------------------
;; Small helpers
;; ---------------------------------------------------------------------

(defun my/np--fit (s width)
  (truncate-string-to-width (or s "") width 0 ?\s t))

(defun my/np--fmt-time (us)
  (let* ((s (max 0 (round (/ (or us 0) 1000000.0))))
         (m (/ s 60)) (sec (% s 60)))
    (format "%d:%02d" m sec)))

(defun my/np--bar (frac width)
  (let* ((frac (max 0.0 (min 1.0 (or frac 0.0))))
         (filled (round (* frac width))))
    (concat (propertize (make-string filled ?█) 'face 'my/np-progress)
            (propertize (make-string (max 0 (- width filled)) ?░)
                        'face 'my/np-progress-empty))))

(defun my/np--status-glyph ()
  (pcase my/np--playback-status
    ("Playing" (propertize "▶" 'face 'my/np-status-playing))
    ("Paused" (propertize "⏸" 'face 'my/np-status-paused))
    (_ (propertize "⏹" 'face 'my/np-muted))))

;; ---------------------------------------------------------------------
;; Refresh
;; ---------------------------------------------------------------------

(defun my/np-refresh ()
  "Poll MPRIS for the focused player's state and refresh the widget."
  (interactive)
  (if (not (executable-find "busctl"))
      (setq my/np--status "error: busctl not found")
    (let* ((players (my/np--list-players))
           (bus (my/np--choose-player players)))
      (setq my/np--player bus)
      (if (null bus)
          (setq my/np--status "idle" my/np--meta nil my/np--playback-status nil
                my/np--art-path nil)
        (let* ((status (my/np--player-status bus))
               (meta-hash (my/np--get-prop
                           bus "/org/mpris/MediaPlayer2"
                           "org.mpris.MediaPlayer2.Player" "Metadata"))
               (pos (my/np--get-prop
                     bus "/org/mpris/MediaPlayer2"
                     "org.mpris.MediaPlayer2.Player" "Position"))
               (trackid (my/np--meta-field meta-hash "mpris:trackid"))
               (title (my/np--meta-field meta-hash "xesam:title"))
               (artist-list (my/np--meta-field meta-hash "xesam:artist"))
               (album (my/np--meta-field meta-hash "xesam:album"))
               (art-url (my/np--meta-field meta-hash "mpris:artUrl"))
               (length-us (my/np--meta-field meta-hash "mpris:length"))
               (track-changed (not (equal trackid (plist-get my/np--meta :trackid)))))
          (setq my/np--status "ready"
                my/np--playback-status status
                my/np--position-us (or pos 0)
                my/np--meta (list :trackid trackid
                                   :title (or (and (stringp title) (not (string-empty-p title)) title)
                                              (my/np--player-identity bus))
                                   :artist (if (consp artist-list)
                                               (string-join artist-list ", ")
                                             "")
                                   :album (or album "")
                                   :length-us (or length-us 0)))
          (when track-changed (my/np--maybe-fetch-art art-url))))
      (my/np--render-if-visible))))

(defun my/np--render-if-visible ()
  "Rebuild the widget in place, only if its window is actually on screen.
Deliberately checks `get-buffer-window' (displayed), not `get-buffer'
(merely exists), and rebuilds via `my/np--build' rather than
`my/np-open': this runs off a 1-second poll timer, and stealing focus
back to the widget every second the buffer happens to still exist --
rather than only while it's the thing on screen -- would make it
impossible to work in any other buffer once the widget had ever been
opened once."
  (when (get-buffer-window my/np-buffer-name)
    (my/np--build)))

(defun my/np-summary-string ()
  "Compact now-playing chip for the dashboard footer, or nil if idle."
  (when (and my/np--player my/np--meta (string= my/np--status "ready"))
    (let ((title (plist-get my/np--meta :title))
          (artist (plist-get my/np--meta :artist)))
      (format "%s %s"
              (if (equal my/np--playback-status "Playing") "♪" "⏸")
              (my/np--fit (if (and artist (not (string-empty-p artist)))
                               (format "%s — %s" title artist)
                             (or title ""))
                          36)))))

;; ---------------------------------------------------------------------
;; Rendering
;; ---------------------------------------------------------------------

(defun my/np--apply-alignment (start end)
  (let ((prefix (propertize " " 'display '(space :align-to 2))))
    (put-text-property start end 'line-prefix prefix)
    (put-text-property start end 'wrap-prefix prefix)))

(defun my/np--card (lines width)
  (let* ((content-width (max 1 (- width 4)))
         (top (concat "╭" (make-string (- width 2) ?─) "╮"))
         (bot (concat "╰" (make-string (- width 2) ?─) "╯")))
    (append
     (list (propertize top 'face 'my/np-border))
     (mapcar (lambda (l)
               (concat (propertize "│ " 'face 'my/np-border)
                       (my/np--fit l content-width)
                       (propertize " │" 'face 'my/np-border)))
             lines)
     (list (propertize bot 'face 'my/np-border)))))

(defun my/np--insert-art ()
  "Insert cached album art centered on its own line. Return non-nil on success."
  (when (and my/np--art-path (file-readable-p my/np--art-path) (display-graphic-p))
    (let ((img (ignore-errors
                 (create-image my/np--art-path nil nil :max-width 120 :max-height 120))))
      (when img
        (let* ((w (car (image-size img t)))
               (total-px (* my/np--width (max 1 (frame-char-width))))
               (pad-px (max 0 (round (/ (- total-px w) 2.0)))))
          (insert (propertize " " 'display `(space :width (,pad-px))))
          (insert-image img)
          (insert "\n\n")
          t)))))

(defun my/np--insert-note-icon ()
  (let ((icon (or (and (fboundp 'nerd-icons-mdicon)
                        (ignore-errors
                          (nerd-icons-mdicon "nf-md-music_note" :height 2.5
                                             :face 'my/np-muted)))
                   (propertize "♪" 'face '(:height 2.5 :inherit my/np-muted)))))
    (insert (make-string (max 0 (/ my/np--width 2)) ?\s) icon "\n\n")))

(defun my/np--compute-width ()
  (setq my/np--width (max 36 (min 60 (- (window-body-width) 4)))))

(defun my/np-open ()
  "Open the now-playing buffer, switching to it."
  (interactive)
  (my/np--build)
  (switch-to-buffer (get-buffer-create my/np-buffer-name)))

(defun my/np--build ()
  "Render current state into the now-playing buffer, without selecting it."
  (let ((buf (get-buffer-create my/np-buffer-name))
        (win (or (get-buffer-window my/np-buffer-name) (selected-window))))
    (with-selected-window win
      (with-current-buffer buf
        (let ((inhibit-read-only t))
          (my/np--compute-width)
          (erase-buffer)
          (insert (propertize "Now Playing" 'face 'my/np-header) "\n\n")
          (cond
           ((string-prefix-p "error" my/np--status)
            (insert (propertize (concat "  " my/np--status) 'face 'error) "\n"))
           ((not my/np--player)
            (insert (propertize "  No MPRIS player found." 'face 'my/np-muted) "\n")
            (insert (propertize "  Open Spotify, a browser tab, mpv... then press r."
                                'face 'my/np-muted) "\n"))
           (t
            (unless (my/np--insert-art) (my/np--insert-note-icon))
            (let* ((meta my/np--meta)
                   (title (plist-get meta :title))
                   (artist (plist-get meta :artist))
                   (album (plist-get meta :album))
                   (len (or (plist-get meta :length-us) 0))
                   (frac (if (> len 0) (/ (float my/np--position-us) len) 0.0))
                   (time-str (format "%s / %s"
                                     (my/np--fmt-time my/np--position-us)
                                     (my/np--fmt-time len)))
                   ;; Size the bar off the *measured* time string, not a
                   ;; fixed guess -- long durations ("104:32 / 120:00")
                   ;; would otherwise overflow the card and get clipped.
                   (bar-w (max 10 (- my/np--width 4 2 (string-width time-str))))
                   (players (my/np--list-players))
                   (lines
                    (delq nil
                          (list
                           (concat (my/np--status-glyph) "  "
                                   (propertize (or title "—") 'face 'my/np-title))
                           (and artist (not (string-empty-p artist))
                                (propertize artist 'face 'my/np-artist))
                           (and album (not (string-empty-p album))
                                (propertize album 'face 'my/np-album))
                           ""
                           (concat (my/np--bar frac bar-w) "  "
                                   (propertize time-str 'face 'my/np-muted))))))
              (dolist (l (my/np--card lines my/np--width)) (insert l "\n"))
              (insert "\n")
              (when (> (length players) 1)
                (insert (propertize
                         (format "  %s  ·  %d players found — [ / ] to switch"
                                 (my/np--player-identity my/np--player)
                                 (length players))
                         'face 'my/np-muted)
                        "\n")))))
          (insert "\n")
          (insert (propertize
                   "RET play/pause   n next   p prev   [ ] switch player   r refresh   q quit"
                   'face 'my/np-muted)
                  "\n")
          (my/np--apply-alignment (point-min) (point-max))
          (my/np-mode)
          (goto-char (point-min)))))))

;; ---------------------------------------------------------------------
;; Commands
;; ---------------------------------------------------------------------

(defun my/np-toggle-play ()
  (interactive)
  (when my/np--player
    (my/np--call-method my/np--player "PlayPause")
    (run-at-time 0.15 nil #'my/np-refresh)))

(defun my/np-next-track ()
  (interactive)
  (when my/np--player
    (my/np--call-method my/np--player "Next")
    (run-at-time 0.15 nil #'my/np-refresh)))

(defun my/np-prev-track ()
  (interactive)
  (when my/np--player
    (my/np--call-method my/np--player "Previous")
    (run-at-time 0.15 nil #'my/np-refresh)))

(defun my/np-next-player ()
  (interactive)
  (let ((players (my/np--list-players)))
    (when (> (length players) 1)
      (let* ((idx (or (cl-position my/np--player players :test #'equal) -1))
             (next (nth (mod (1+ idx) (length players)) players)))
        (setq my/np--player next)
        (my/np-refresh)))))

(defun my/np-prev-player ()
  (interactive)
  (let ((players (my/np--list-players)))
    (when (> (length players) 1)
      (let* ((idx (or (cl-position my/np--player players :test #'equal) 0))
             (prev (nth (mod (1- idx) (length players)) players)))
        (setq my/np--player prev)
        (my/np-refresh)))))

(define-derived-mode my/np-mode special-mode "NowPlaying"
  "Major mode for the native MPRIS now-playing widget."
  (setq buffer-read-only t
        truncate-lines t
        cursor-type nil)
  (display-line-numbers-mode -1)
  (evil-define-key '(normal motion) my/np-mode-map
    (kbd "RET") #'my/np-toggle-play
    (kbd "n") #'my/np-next-track
    (kbd "p") #'my/np-prev-track
    (kbd "]") #'my/np-next-player
    (kbd "[") #'my/np-prev-player
    (kbd "r") #'my/np-refresh
    (kbd "g") #'my/np-refresh
    (kbd "q") #'quit-window))

(evil-define-key 'normal 'global (kbd "<leader>o p") #'my/np-open)

(with-eval-after-load 'which-key
  (which-key-add-key-based-replacements "SPC o p" "now playing"))

;; Global media keys, if the window manager forwards them to Emacs.
(dolist (binding `((,(kbd "<XF86AudioPlay>") . my/np-toggle-play)
                   (,(kbd "<XF86AudioNext>") . my/np-next-track)
                   (,(kbd "<XF86AudioPrev>") . my/np-prev-track)))
  (global-set-key (car binding) (cdr binding)))

;; Local IPC, not a network call -- cheap enough to poll every second
;; for a smooth progress bar. See the note at the top of this file on
;; why this deliberately does NOT also poke the dashboard on tick.
(unless my/np--poll-timer
  (setq my/np--poll-timer (run-at-time 0.5 my/np-poll-seconds #'my/np-refresh)))

(provide 'init-nowplaying)
;;; init-nowplaying.el ends here
