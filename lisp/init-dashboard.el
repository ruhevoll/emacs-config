;;; init-dashboard.el --- A hand-built "command center" home screen -*- lexical-binding: t; -*-

;;; Commentary:
;; A fully custom start screen, built directly on `svg-lib' and `svg.el'
;; instead of the `dashboard' package's plain-text section renderer:
;; a live SVG clock, colored pill buttons and TODO-state badges, and a
;; real two-column card grid. Everything here is plain-text-safe in a
;; fallback sense (labels are passed as the image's alt text), but the
;; visual payoff needs a graphical frame with SVG support
;; (`(image-type-available-p 'svg)') to actually render -- Emacs 30 with
;; librsvg, which is what this machine has.

;;; Code:

(require 'cl-lib)

(use-package svg-lib)

(defconst my/dash-buffer-name "*dashboard*")
(defconst my/dash-width 100
  "Target design width, in columns.")

(defvar my/dash-clock-marker nil
  "Marker at the start of the clock image's character span.
On tick, the span's end is found live via `next-single-property-change'
rather than assumed, so the whole image gets replaced atomically --
see the note on `my/dash--tick-clock' for why that matters.")
(defvar my/dash-clock-timer nil)
(defvar my/dash-weather-cache nil
  "Plain \"<condition> <temp>\" string, or nil until the first fetch lands.")

(defvar my/dash--focus-index-table (make-hash-table :test 'equal)
  "Per-buffer keyboard-focus index, keyed by buffer name.
This navigation layer is shared by every desk built on top of it (the
home dashboard, the Notes desk, ...), not just *dashboard* -- so the
state can't be a single global value the way `my/dash-clock-marker' is
(that one really does only ever apply to *dashboard*). It also can't
be plain buffer-local: `kill-all-local-variables' runs on every desk
rebuild (each rebuild re-invokes the buffer's major mode), which would
reset a buffer-local index to its default on every refresh instead of
preserving where you were. Keying by buffer name in a table that isn't
itself buffer-local gets both properties: survives a same-buffer
rebuild, never leaks between different desk buffers.")
(defvar my/dash--focus-overlay-table (make-hash-table :test 'equal)
  "Per-buffer keyboard-focus overlay, keyed by buffer name.
See `my/dash--focus-index-table' for why this is keyed instead of a
single global or a buffer-local variable.")

(defun my/dash--focus-index ()
  (gethash (buffer-name) my/dash--focus-index-table 0))

(defun my/dash--set-focus-index (n)
  (puthash (buffer-name) n my/dash--focus-index-table))

(defun my/dash--focus-overlay ()
  (gethash (buffer-name) my/dash--focus-overlay-table))

;; ---------------------------------------------------------------------
;; Faces
;; ---------------------------------------------------------------------
;; These used to come for free from the `dashboard' package's own
;; `defface' calls; dropping that package means this module owns them
;; now. The Anthropic theme files override the actual colors via
;; `custom-theme-set-faces' -- these are just the fallback specs.

(defface dashboard-pill
  '((t :inherit link :weight bold))
  "Fallback text color for solid pill buttons/badges.")

(defface dashboard-navigator
  '((t :inherit link :weight bold))
  "Fallback color for outlined (non-solid) pills, e.g. the date badge.")

(defface dashboard-banner-logo-title
  '((t :inherit font-lock-keyword-face :weight bold :height 1.2))
  "Face for the dashboard greeting line.")

(defface dashboard-no-items-face
  '((t :inherit shadow))
  "Face for dim/secondary dashboard text.")

(defface dashboard-footer-face
  '((t :inherit shadow :slant italic))
  "Face for the dashboard footer quote.")

(defface dashboard-card-border
  '((t :inherit shadow))
  "Face for the card box-drawing borders.")

(defface my/dash-focus-row
  '((t :inherit highlight :extend t))
  "Background for the keyboard-focused card row.
Reliable only for plain propertized text -- an SVG pill's `display'
image property overrides face rendering entirely (see HANDOFF.md's
image-span notes), so pills rely on `my/dash-focus-marker' instead.")

(defface my/dash-focus-marker
  '((t :inherit dashboard-navigator :weight bold))
  "Marker glyph shown just before whatever has keyboard focus.")

;; ---------------------------------------------------------------------
;; Small layout helpers
;; ---------------------------------------------------------------------

(defun my/dash--fit (s width)
  "Truncate or pad STRING S to exactly WIDTH columns."
  (truncate-string-to-width (or s "") width 0 ?\s t))

(defun my/dash--pixel-cols (str)
  "Rendered pixel width of STR (image display properties included),
in units of `frame-char-width'. Plain character counting
(`string-width') is exact for plain text but silently wrong for a
string carrying an image `display' property -- e.g. an svg-lib pill
renders noticeably wider per label character than a monospace text
cell does, so estimating its width from the label's character count
alone systematically under-centers it. `string-pixel-width' measures
what will actually be drawn, images included."
  (/ (float (string-pixel-width str)) (frame-char-width)))

(defun my/dash--center-in-block (s)
  "Left-pad STRING S (plain or image-bearing) to visually center it
within `my/dash-width' columns."
  (let ((pad (max 0 (round (/ (- my/dash-width (my/dash--pixel-cols s)) 2)))))
    (concat (make-string pad ?\s) s)))

(defun my/dash--insert-line (s)
  "Insert S followed by a newline.
No left-margin is added here: the whole buffer's block-to-window
alignment is applied once, after all content exists, as a live
`line-prefix' display spec (see `my/dash--apply-alignment') rather
than as literal space characters baked in at insertion time. A
literal-character margin is frozen at whatever the window happened to
measure at render time; if the window manager resizes the frame
afterward (routine right after `emacs-startup-hook' fires, before some
window managers finish placing the frame), the padding goes stale and
the whole dashboard reads as jammed into a corner. A `line-prefix' is
recomputed by the display engine on every redraw, so it can't go
stale."
  (insert s "\n"))

(defun my/dash--color (face attr)
  (face-attribute face attr nil 'default))

(defun my/dash--card (title lines width)
  "Return the lines of a box-drawn card of total WIDTH titled TITLE."
  (let* ((content-width (- width 4))
         (title-tag (format " %s " title))
         (dashes (max 0 (- width 2 (string-width title-tag))))
         (top (concat "╭" title-tag (make-string dashes ?─) "╮"))
         (bottom (concat "╰" (make-string (- width 2) ?─) "╯")))
    (append
     (list (propertize top 'face 'dashboard-card-border))
     (if lines
         (mapcar (lambda (l)
                   (concat (propertize "│ " 'face 'dashboard-card-border)
                           (my/dash--fit l content-width)
                           (propertize " │" 'face 'dashboard-card-border)))
                 lines)
       (list (concat (propertize "│ " 'face 'dashboard-card-border)
                     (propertize (my/dash--fit "Nothing here." content-width)
                                 'face 'dashboard-no-items-face)
                     (propertize " │" 'face 'dashboard-card-border))))
     (list (propertize bottom 'face 'dashboard-card-border)))))

(defun my/dash--side-by-side (left right gap)
  "Zip LEFT and RIGHT (lists of equal-width strings) into GAP-separated lines."
  (let* ((n (max (length left) (length right)))
         (lw (if left (string-width (car left)) 0))
         (rw (if right (string-width (car right)) 0))
         (spacer (make-string gap ?\s)))
    (cl-loop for i from 0 below n
             collect (concat (or (nth i left) (make-string lw ?\s))
                              spacer
                              (or (nth i right) (make-string rw ?\s))))))

(defun my/dash--insert-lines (lines)
  "Insert LINES (each already exactly `my/dash-width' columns)."
  (dolist (l lines)
    (my/dash--insert-line l)))

(defun my/dash--apply-alignment (start end)
  "Give the whole block between START and END a live, resize-responsive
horizontal center-alignment via a `line-prefix'/`wrap-prefix' display
spec, instead of literal leading spaces computed once at insertion
time. `:align-to' numbers are in character-width units (verified
against the old `dashboard' package's own `dashboard-center-text',
which derives its `:align-to' argument by converting a measured pixel
width into character units before using it the same way)."
  (let ((prefix (propertize " " 'display
                             `(space :align-to (- center ,(/ my/dash-width 2))))))
    (put-text-property start end 'line-prefix prefix)
    (put-text-property start end 'wrap-prefix prefix)))

(defun my/dash--vertically-center (start end)
  "Insert enough blank lines before START to vertically center the
START..END block in the current window."
  (let* ((content-lines (count-lines start end))
         (pad-lines (max 0 (/ (- (window-body-height) content-lines) 2))))
    (goto-char start)
    (insert (make-string pad-lines ?\n))))

(defun my/dash--pill (label bg fg &rest style)
  (apply #'svg-lib-tag label nil
         :background bg :foreground fg :stroke 0 :radius 6
         :padding 2 :margin 1 :height 1.3 :font-size 13
         style))

(defun my/dash--pill-string (label bg fg &rest style)
  "Return LABEL as a string displaying a solid pill image.
Returning a string (rather than inserting via `insert-image') lets
callers measure the real rendered width with `string-pixel-width'
before deciding how much padding a row needs."
  (propertize label 'display (apply #'my/dash--pill label bg fg style)))

(defun my/dash--action-at (pos)
  "Find `my/dash-action' at POS, or on the previous char (gap after pill)."
  (or (and pos (< pos (point-max))
           (get-text-property pos 'my/dash-action))
      (and pos (> pos (point-min))
           (get-text-property (1- pos) 'my/dash-action))
      (and pos (< (1+ pos) (point-max))
           (get-text-property (1+ pos) 'my/dash-action))))

(defun my/dash--activate-at-point (&optional pos)
  "Run the dashboard pill action under POS (or point).
Evil normal-state does not reliably honor text-property keymaps on
`display' image pills, so mode-map RET/mouse routes here instead."
  (interactive)
  (let* ((pos (or (and (eventp last-command-event)
                       (mouse-event-p last-command-event)
                       (posn-point (event-start last-command-event)))
                  pos
                  (point)))
         (action (my/dash--action-at pos)))
    (cond
     ((null action)
      (message "No action here — move onto a pill button (or click it)"))
     ((commandp action)
      (call-interactively action))
     ((functionp action)
      (funcall action))
     (t (message "Invalid dashboard action")))))

(defun my/dash--button-string (label bg fg action help)
  "Return a clickable pill-button string, plus a trailing plain space.
ACTION is stored on the text as `my/dash-action' and invoked via
`my/dash--activate-at-point' (works with evil RET)."
  (let ((map (let ((m (make-sparse-keymap)))
               (define-key m (kbd "RET") #'my/dash--activate-at-point)
               (define-key m (kbd "<return>") #'my/dash--activate-at-point)
               (define-key m [mouse-1] #'my/dash--activate-at-point)
               (define-key m [mouse-2] #'my/dash--activate-at-point)
               m)))
    (concat
     (propertize label
                 'display (my/dash--pill label bg fg)
                 'help-echo help
                 'follow-link t
                 'pointer 'hand
                 'my/dash-action action
                 'keymap map)
     ;; Trailing gap also carries the action so point after the image still works.
     (propertize " " 'my/dash-action action 'keymap map 'help-echo help))))

(defun my/dash--actionable (text action &optional help label)
  "Propertize plain TEXT (no image) as a navigable/clickable dashboard row.
Unlike `my/dash--button-string', this carries no `display' image, so
the focus overlay's background face (see `my/dash-focus-row') renders
normally -- this is what makes card rows (Tasks/Notes/Projects/
Bookmarks) reliable focus targets where pills are not.
LABEL, if given, overrides TEXT as the short description shown in the
echo area when this row has keyboard focus."
  (let ((map (let ((m (make-sparse-keymap)))
               (define-key m (kbd "RET") #'my/dash--activate-at-point)
               (define-key m (kbd "<return>") #'my/dash--activate-at-point)
               (define-key m [mouse-1] #'my/dash--activate-at-point)
               (define-key m [mouse-2] #'my/dash--activate-at-point)
               m)))
    (propertize text
                'my/dash-action action
                'help-echo help
                'follow-link t
                'pointer 'hand
                'keymap map
                'my/dash-label label)))

;; ---------------------------------------------------------------------
;; Data
;; ---------------------------------------------------------------------

(defun my/dash-tasks (&optional limit)
  "Collect up to LIMIT open TODO/NEXT/WAITING entries across `org-agenda-files'."
  (require 'org)
  (let (entries)
    (dolist (file (org-agenda-files))
      (when (file-exists-p file)
        (with-current-buffer (find-file-noselect file)
          (org-with-wide-buffer
           (goto-char (point-min))
           (while (re-search-forward org-heading-regexp nil t)
             (let ((state (org-get-todo-state)))
               (when (member state '("TODO" "NEXT" "WAITING"))
                 (let* ((title (org-get-heading t t t t))
                        (ts (or (org-entry-get nil "SCHEDULED")
                                (org-entry-get nil "DEADLINE")))
                        (time (and ts (ignore-errors (org-time-string-to-time ts))))
                        (marker (save-excursion
                                  (org-back-to-heading t)
                                  (point-marker))))
                   (push (list :state state :title title :time time :marker marker)
                         entries)))))))))
    (setq entries
          (sort entries
                (lambda (a b)
                  (cond ((and (plist-get a :time) (plist-get b :time))
                         (time-less-p (plist-get a :time) (plist-get b :time)))
                        ((plist-get a :time) t)
                        (t nil)))))
    (if limit (seq-take entries limit) entries)))

(defun my/dash-notes (&optional limit)
  "Collect up to LIMIT most recently modified org-roam file-level notes."
  (if (not (fboundp 'org-roam-node-list))
      nil
    (let* ((nodes (seq-filter (lambda (n) (zerop (org-roam-node-level n)))
                               (org-roam-node-list)))
           (sorted (sort nodes (lambda (a b)
                                  (time-less-p (org-roam-node-file-mtime b)
                                               (org-roam-node-file-mtime a))))))
      (if limit (seq-take sorted limit) sorted))))

(defun my/dash-projects (&optional limit)
  (let ((projects (if (fboundp 'projectile-relevant-known-projects)
                       (projectile-relevant-known-projects)
                     (bound-and-true-p projectile-known-projects))))
    (if limit (seq-take projects limit) projects)))

(defun my/dash-bookmarks (&optional limit)
  (require 'bookmark)
  (bookmark-maybe-load-default-file)
  (if limit (seq-take bookmark-alist limit) bookmark-alist))

;; Weather summary comes from init-weather.el (NWS). The weather
;; module owns fetch + cache; we only read `my/wx-summary-string'.
;; Legacy `my/dash-weather-cache' is kept as a thin alias so any
;; lingering references keep working.
(defvar my/dash-weather-cache nil)

(defun my/dash-update-weather ()
  "Refresh weather data via the NWS weather module (if loaded)."
  (when (fboundp 'my/wx-refresh)
    (my/wx-refresh)))

(defun my/dash--weather-line ()
  (if (fboundp 'my/wx-summary-string)
      (my/wx-summary-string)
    (or my/dash-weather-cache "weather loading…")))

;; ---------------------------------------------------------------------
;; Rendering
;; ---------------------------------------------------------------------

(defun my/dash--greeting ()
  (let ((hour (string-to-number (format-time-string "%H"))))
    (cond ((< hour 12) "Good morning.")
          ((< hour 18) "Good afternoon.")
          (t "Good evening."))))

(defun my/dash--task-tag (state)
  "Colored, fixed-width state tag. Plain text (not an image) so it
composes safely inside a box-drawn card without throwing off the
column math the way an embedded image's approximate width would."
  (pcase state
    ("TODO" (propertize "TODO" 'face 'org-todo))
    ("NEXT" (propertize "NEXT" 'face 'org-todo-next))
    ("WAITING" (propertize "WAIT" 'face 'org-todo-waiting))
    (_ "    ")))

(defun my/dash--tasks-card-lines (width)
  (let* ((tasks (my/dash-tasks 6))
         (content-width (- width 4)))
    (my/dash--card
     "Tasks"
     (when tasks
       (mapcar
        (lambda (task)
          (let* ((time (plist-get task :time))
                 (date (if time (format-time-string "%m/%d" time) "    "))
                 (tag (my/dash--task-tag (plist-get task :state)))
                 (raw-title (plist-get task :title))
                 (title (my/dash--fit raw-title (- content-width 11)))
                 (line (format "%s %s %s" tag date title))
                 (marker (plist-get task :marker)))
            (if (and marker (marker-buffer marker))
                (my/dash--actionable
                 line
                 (lambda (&rest _)
                   (interactive)
                   (switch-to-buffer (marker-buffer marker))
                   (goto-char marker)
                   (org-reveal)
                   (recenter))
                 "Jump to this task"
                 raw-title)
              line)))
        tasks))
     width)))

(defun my/dash--notes-card-lines (width)
  (let ((notes (my/dash-notes 6)))
    (my/dash--card "Recent Notes"
                   (when notes
                     (mapcar
                      (lambda (n)
                        (my/dash--actionable
                         (org-roam-node-title n)
                         (lambda (&rest _) (interactive) (org-roam-node-visit n))
                         "Open this note"))
                      notes))
                   width)))

(defun my/dash--projects-card-lines (width)
  (let ((projects (my/dash-projects 6)))
    (my/dash--card "Projects"
                   (when projects
                     (mapcar
                      (lambda (p)
                        (my/dash--actionable
                         (abbreviate-file-name p)
                         (lambda (&rest _)
                           (interactive)
                           (if (fboundp 'projectile-switch-project-by-name)
                               (projectile-switch-project-by-name p)
                             (dired p)))
                         "Switch to this project"))
                      projects))
                   width)))

(defun my/dash--bookmarks-card-lines (width)
  (let ((marks (my/dash-bookmarks 6)))
    (my/dash--card "Bookmarks"
                   (when marks
                     (mapcar
                      (lambda (b)
                        (my/dash--actionable
                         (car b)
                         (lambda (&rest _) (interactive) (bookmark-jump (car b)))
                         "Jump to this bookmark"))
                      marks))
                   width)))

(defun my/dash--insert-two-cards (left-lines right-lines)
  (my/dash--insert-lines (my/dash--side-by-side left-lines right-lines 2)))

(defun my/dash--secretary-card-lines (width)
  "The Tars hero card: status line only, no transcript -- the
full conversation lives in the desk (`s' or `SPC o s'), this is just
enough to see at a glance whether anything needs your attention."
  (my/dash--card
   "Tars"
   (list (if (fboundp 'my/secretary-status-line)
             (my/secretary-status-line)
           "Tars module not loaded.")
         (propertize "a ask   ·   s open conversation"
                     'face 'dashboard-no-items-face))
   width))

(defun my/dash--insert-hero ()
  "Live clock + date pills, centered as one row using measured pixel width."
  (let* ((clock-text (format-time-string "%H:%M"))
         (date-text (format-time-string "%A, %B %-d"))
         (clock-str (my/dash--pill-string clock-text
                                           (my/dash--color 'dashboard-pill :background)
                                           (my/dash--color 'dashboard-pill :foreground)
                                           :font-size 30 :height 2.0 :padding 3))
         (date-str (my/dash--pill-string date-text
                                          (my/dash--color 'default :background)
                                          (my/dash--color 'dashboard-navigator :foreground)
                                          :font-size 16 :height 2.0 :padding 3 :stroke 1.5))
         (row (concat clock-str "  " date-str))
         (pad (max 0 (round (/ (- my/dash-width (my/dash--pixel-cols row)) 2)))))
    (insert (make-string pad ?\s))
    (setq my/dash-clock-marker (point-marker))
    (insert clock-str "  " date-str)
    (insert "\n\n")))

(defconst my/dash--more-actions
  (list (cons "Agenda" (lambda () (org-agenda)))
        (cons "Radar" (lambda () (my/radar-open)))
        (cons "Now Playing" (lambda () (my/np-open)))
        (cons "2048" (lambda () (my/2048)))
        (cons "City" (lambda () (my/city-open)))
        (cons "Capture" (lambda () (org-capture)))
        (cons "Config" (lambda () (find-file (locate-user-emacs-file "init.el")))))
  "Secondary dashboard actions, reachable via the More menu (`m').
These aren't things you need every morning -- they stay one prompt
away instead of competing with the primary row for attention.")

(defun my/dash-more ()
  "Prompt for one of the secondary dashboard actions and run it."
  (interactive)
  (let* ((choice (completing-read "Open: " (mapcar #'car my/dash--more-actions) nil t))
         (fn (cdr (assoc choice my/dash--more-actions))))
    (when fn (funcall fn))))

(defun my/dash--insert-quick-actions ()
  "Primary pill row -- just the desks actually opened every morning.
Everything else lives behind `my/dash-more' (the More pill, or `m')."
  (let* ((bg (my/dash--color 'dashboard-pill :background))
         (fg (my/dash--color 'dashboard-pill :foreground))
         (row (concat
               (my/dash--button-string "Calendar" bg fg
                                        (lambda (&rest _) (interactive) (my/cal-open))
                                        "Open the calendar")
               (my/dash--button-string "Mail" bg fg
                                        (lambda (&rest _) (interactive)
                                          (if (fboundp 'my/mail-open)
                                              (my/mail-open)
                                            (message "Mail module not loaded")))
                                        "Open the mail desk")
               (my/dash--button-string "Weather" bg fg
                                        (lambda (&rest _) (interactive) (my/wx-open))
                                        "Open the weekly weather forecast")
               (my/dash--button-string "News" bg fg
                                        (lambda (&rest _) (interactive)
                                          (if (fboundp 'my/news-open)
                                              (my/news-open)
                                            (message "News module not loaded")))
                                        "Open the X/RSS news desk")
               (my/dash--button-string "Notes" bg fg
                                        (lambda (&rest _) (interactive)
                                          (if (fboundp 'my/notes-desk-open)
                                              (my/notes-desk-open)
                                            (org-roam-node-find)))
                                        "Open the Notes desk (courses, independent study, papers)")
               (my/dash--button-string "Dev" bg fg
                                        (lambda (&rest _) (interactive)
                                          (if (fboundp 'my/dev-desk-open)
                                              (my/dev-desk-open)
                                            (message "Dev desk module not loaded")))
                                        "Open the Dev desk (TeX documents, code projects)")
               (my/dash--button-string "More" bg fg
                                        (lambda (&rest _) (interactive) (my/dash-more))
                                        "Agenda, Radar, Now Playing, 2048, City, Capture, Config")))
         (pad (max 0 (round (/ (- my/dash-width (my/dash--pixel-cols row)) 2)))))
    (insert (make-string pad ?\s) row)
    (insert "\n\n")))

(defun my/dash-ask-secretary ()
  "Ask the secretary something without leaving the dashboard.
The reply lands back in the Tars card in place -- see the
SILENT-threading note on `my/secretary-send'."
  (interactive)
  (if (not (fboundp 'my/secretary-send))
      (message "Tars module not loaded")
    (let ((text (read-string "Ask secretary: ")))
      (unless (string-empty-p (string-trim text))
        (my/secretary-send text t)))))

(defun my/dash-open-secretary ()
  (interactive)
  (if (fboundp 'my/secretary-open)
      (my/secretary-open)
    (message "Tars module not loaded")))

(defun my/dash--maybe-auto-greet-secretary ()
  "Kick off a silent greeting the first time the dashboard is seen
this session (empty history), so the Tars card already has
something to say instead of a bare placeholder. Self-limiting: greet
pushes a history entry synchronously before its async reply lands, so
the dashboard rebuild that reply triggers won't re-fire this."
  (when (and (fboundp 'my/secretary-greet)
             (fboundp 'my/secretary--api-key)
             (boundp 'my/secretary--history)
             (my/secretary--api-key)
             (not my/secretary--history))
    (my/secretary-greet t)))

;; ---------------------------------------------------------------------
;; Keyboard navigation across every actionable item
;; ---------------------------------------------------------------------
;; The buffer's `cursor-type' is nil (hidden, for the clean command-center
;; look), so keyboard movement gets no feedback for free the way it would
;; in an ordinary text buffer. `my/dash--focus-overlay' (background face
;; + a marker glyph in `before-string') plus an echo-area message are the
;; two channels that stand in for a visible cursor -- the overlay's face
;; only actually paints for plain-text card rows (an SVG pill's `display'
;; property overrides face rendering, per HANDOFF.md), so the marker glyph
;; and the echo message are what carry pills.

(defun my/dash--action-start-positions ()
  "Ordered list of buffer positions where a `my/dash-action' run begins."
  (let (positions (pos (point-min)))
    (while (< pos (point-max))
      (let ((val (get-text-property pos 'my/dash-action))
            (next (next-single-property-change pos 'my/dash-action nil (point-max))))
        (when val (push pos positions))
        (setq pos next)))
    (nreverse positions)))

(defun my/dash--focus-label (pos)
  "Short description of the action run starting at POS.
Falls back to the run's own text, bounded by wherever the run
actually ends -- not a flat character count, which would otherwise
bleed into whatever plain text follows a short run (e.g. a bookmark
name shorter than the cap)."
  (or (get-text-property pos 'my/dash-label)
      (let ((end (min (point-max)
                       (+ pos 40)
                       (next-single-property-change pos 'my/dash-action nil (point-max)))))
        (string-trim (substring-no-properties (buffer-substring pos end))))))

(defun my/dash--set-focus-overlay (start end)
  "Highlight the [START, END) action run as keyboard-focused.
The `before-string' marker glyph is display-only decoration -- it
draws an extra column that isn't reserved by the box-drawn cards'
fixed-width math (`my/dash--fit'/`truncate-string-to-width' sized
each row *before* any marker existed), so adding it to a card row
shifts that one row's right border out of line with every other row
in the card. Restrict it to pill buttons (image `display' spans,
identified by checking START), which sit in a plain centered row with
no border to misalign. Card rows rely on the background face alone,
which repaints existing columns instead of adding one."
  (let ((ov (my/dash--focus-overlay)))
    (unless (overlayp ov)
      (setq ov (make-overlay start end))
      (puthash (buffer-name) ov my/dash--focus-overlay-table))
    (move-overlay ov start end)
    (overlay-put ov 'face 'my/dash-focus-row)
    (overlay-put ov 'before-string
                 (and (get-text-property start 'display)
                      (propertize "▸" 'face 'my/dash-focus-marker)))))

(defun my/dash--apply-focus ()
  "Move point to this buffer's focused action (see
`my/dash--focus-index-table'), highlight it, and describe it in the
echo area."
  (let ((stops (my/dash--action-start-positions)))
    (if (null stops)
        (let ((ov (my/dash--focus-overlay)))
          (when (overlayp ov) (delete-overlay ov)))
      (my/dash--set-focus-index (mod (my/dash--focus-index) (length stops)))
      (let* ((start (nth (my/dash--focus-index) stops))
             (end (next-single-property-change start 'my/dash-action nil (point-max)))
             (label (my/dash--focus-label start))
             (help (get-text-property start 'help-echo)))
        (goto-char start)
        (my/dash--set-focus-overlay start end)
        (message "%s%s" label (if help (format "  —  %s" help) ""))))))

(defun my/dash-next-action ()
  "Move keyboard focus to the next actionable item (pill or card row)."
  (interactive)
  (my/dash--set-focus-index (1+ (my/dash--focus-index)))
  (my/dash--apply-focus))

(defun my/dash-prev-action ()
  "Move keyboard focus to the previous actionable item (pill or card row)."
  (interactive)
  (my/dash--set-focus-index (1- (my/dash--focus-index)))
  (my/dash--apply-focus))

(defun my/dash-open ()
  "Build (or rebuild) the *dashboard* buffer from scratch."
  (interactive)
  (my/dash--maybe-auto-greet-secretary)
  (let ((buf (get-buffer-create my/dash-buffer-name)))
    (with-current-buffer buf
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert "\n\n")
        (my/dash--insert-hero)

        (my/dash--insert-line
         (my/dash--center-in-block
          (propertize (my/dash--greeting) 'face 'dashboard-banner-logo-title)))
        (insert "\n")

        (dolist (l (my/dash--secretary-card-lines my/dash-width))
          (my/dash--insert-line l))
        (insert "\n")

        (my/dash--insert-quick-actions)

        (my/dash--insert-line
         (my/dash--center-in-block
          (propertize
           (concat
            (format "%d packages installed  ·  started in %s  ·  %s"
                    (length package-activated-list)
                    (emacs-init-time "%.2fs")
                    (my/dash--weather-line))
            (let ((np (and (fboundp 'my/np-summary-string) (my/np-summary-string))))
              (if np (concat "  ·  " np) "")))
           'face 'dashboard-no-items-face)))
        (insert "\n")

        ;; --- Card grid ---
        (let ((col (/ (- my/dash-width 2) 2)))
          (my/dash--insert-two-cards (my/dash--tasks-card-lines col)
                                      (my/dash--projects-card-lines col))
          (insert "\n")
          (my/dash--insert-two-cards (my/dash--notes-card-lines col)
                                      (my/dash--bookmarks-card-lines col)))
        (insert "\n")

        (my/dash--insert-line
         (my/dash--center-in-block
          (propertize "While any text editor can save your files, only Emacs can save your soul"
                      'face 'dashboard-footer-face)))
        (insert "\n")

        (my/dash--vertically-center (point-min) (point-max))
        (my/dash--apply-alignment (point-min) (point-max))

        (my/dash-mode)
        (my/dash--apply-focus)))
    (switch-to-buffer buf)))

(defalias 'my/dash-refresh #'my/dash-open)

(defun my/dash--tick-clock ()
  "Replace the clock image in place, without rebuilding the buffer.
Must update the *entire* character span the image covers, not just
one character: an image `display' property spans every character of
its label text (all 5 of \"21:05\"), and Emacs only draws a contiguous
run as a single image when every character in it carries the
identical `display' value. Updating just the first character (the old
bug) left the other four pointing at the stale image object, splitting
the run into two different values -- which Emacs then drew as two
separate images side by side. `next-single-property-change' finds the
true end of the span live, so this always replaces the whole thing
atomically regardless of how long the clock text happens to be."
  (when (and my/dash-clock-marker
             (marker-buffer my/dash-clock-marker)
             (buffer-live-p (marker-buffer my/dash-clock-marker)))
    (with-current-buffer (marker-buffer my/dash-clock-marker)
      (let* ((inhibit-read-only t)
             (start (marker-position my/dash-clock-marker))
             (end (and (< start (point-max))
                       (next-single-property-change start 'display nil (point-max)))))
        (when (and end (> end start))
          (put-text-property
           start end 'display
           (my/dash--pill (format-time-string "%H:%M")
                           (my/dash--color 'dashboard-pill :background)
                           (my/dash--color 'dashboard-pill :foreground)
                           :font-size 30 :height 2.0 :padding 3)))))))

(define-derived-mode my/dash-mode special-mode "Dashboard"
  "Major mode for the custom command-center home screen."
  (setq buffer-read-only t
        truncate-lines t
        cursor-type nil)
  (display-line-numbers-mode -1)
  ;; `evil-define-key', not plain `define-key': evil's normal-state
  ;; map already claims "g" as a prefix (gg, gu, gU, ...) with higher
  ;; precedence than a major-mode keymap, so a plain define-key binding
  ;; here was being silently shadowed -- found and fixed the same bug
  ;; in the calendar module, see the longer note there.
  (evil-define-key '(normal motion) my/dash-mode-map
    (kbd "g") #'my/dash-refresh
    (kbd "q") #'quit-window
    (kbd "a") #'my/dash-ask-secretary
    (kbd "s") #'my/dash-open-secretary
    (kbd "m") #'my/dash-more
    ;; Full-buffer keyboard navigation across every pill + card row --
    ;; TAB/S-TAB are the idiomatic widget-forward/backward keys, j/k are
    ;; the natural "move" muscle memory for a menu-like desk buffer (this
    ;; buffer has nothing worth free line-by-line motion over).
    (kbd "TAB") #'my/dash-next-action
    (kbd "<tab>") #'my/dash-next-action
    (kbd "j") #'my/dash-next-action
    (kbd "S-TAB") #'my/dash-prev-action
    (kbd "<backtab>") #'my/dash-prev-action
    (kbd "k") #'my/dash-prev-action
    ;; Must be evil-define-key: text-property keymaps on display-pills
    ;; are often ignored by evil normal-state RET.
    (kbd "RET") #'my/dash--activate-at-point
    (kbd "<return>") #'my/dash--activate-at-point)
  ;; Mouse clicks still use the text-property map; also bind here so
  ;; clicks work even if point isn't exactly on the char.
  (define-key my/dash-mode-map [mouse-1] #'my/dash--activate-at-point))

(unless my/dash-clock-timer
  (setq my/dash-clock-timer (run-at-time t 30 #'my/dash--tick-clock)))

;; Open on startup exactly like `dashboard-setup-startup-hook' used to:
;; skip it when a file was actually passed on the command line.
(when (< (length command-line-args) 2)
  (add-hook 'emacs-startup-hook #'my/dash-open))

;; Weather refresh is owned by init-weather.el (its own timer + startup
;; fetch). No separate wttr.in poll here anymore.

(provide 'init-dashboard)
;;; init-dashboard.el ends here
