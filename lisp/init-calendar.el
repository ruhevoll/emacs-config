;;; init-calendar.el --- A week-view time-grid calendar -*- lexical-binding: t; -*-

;;; Commentary:
;; A hand-built calendar in the spirit of Outlook/Teams' week view: a
;; 7-day grid with an hourly time axis down the left side, and events
;; drawn as solid colored blocks positioned and sized by their actual
;; time span -- not calfw's plain month grid of day-cells listing
;; event titles as text. Built on the same primitives as the
;; dashboard (`my/dash--pill-string', `my/dash--pixel-cols',
;; `my/dash--color', `my/dash--fit', all defined in init-dashboard.el)
;; so it shares its visual language: pills for badges, real
;; pixel-measured centering, the same theme faces. Those are ordinary
;; function calls resolved when the calendar is actually opened, long
;; after every module has loaded, so it doesn't matter that
;; init-dashboard.el is required later in init.el's load order.
;;
;; Layout is window-responsive both horizontally (day columns grow to
;; fill the frame) and vertically (each 30-minute slot expands to
;; multiple text lines so the grid claims the available height instead
;; of sitting as a small band at the top of a large window). The
;; visible hour range starts at a daytime default and widens on demand
;; for "now" and for events that fall outside it -- so a 21:54 current
;; time still gets hours past 21:00 on screen, with the now-indicator
;; sitting inside the grid rather than jammed against its bottom edge.

;;; Code:

(require 'cl-lib)
(require 'seq)

(defconst my/cal-buffer-name "*calendar*")
(defconst my/cal-axis-width 7
  "Width, in columns, of the hour-label axis on the left.")
(defconst my/cal-min-day-width 12
  "Never shrink a day column narrower than this, even in a tight split.")
(defconst my/cal-side-margin 2
  "Columns of breathing room reserved on the right when sizing day columns.")
(defconst my/cal-max-slot-height 4
  "Cap on how many text lines a single 30-minute slot may grow to.
Without a cap, a short daytime range on a tall monitor would turn
each half-hour into a huge empty block; 3-4 lines already fills the
frame the way Teams/Outlook do without looking sparse.")
(defconst my/cal-chrome-lines 6
  "Approximate non-grid lines (title, header, all-day row, blanks,
footer help). Used when budgeting vertical space for slot height.")

(defvar my/cal-day-width my/cal-min-day-width
  "Current render's day-column width. Recomputed on every open/refresh
from the window's actual width (see `my/cal--compute-dimensions'), so
the grid fills the available space -- wide on a big monitor, narrower
if the window is split -- instead of sitting at a fixed size with
whatever blank space is left over centered around it.")
(defvar my/cal-width
  (+ my/cal-axis-width (* 7 (1+ my/cal-min-day-width)))
  "Current render's total width: axis + 7 day columns, each with a
1-column separator. Recomputed alongside `my/cal-day-width'.")
(defvar my/cal-slot-height 1
  "Current render's lines-per-slot. Recomputed from window height.")

(defconst my/cal-default-start-hour 7)
(defconst my/cal-default-end-hour 21)
(defconst my/cal-slot-minutes 30)
(defconst my/cal-slots-per-hour (/ 60 my/cal-slot-minutes))

(defvar my/cal-start-hour my/cal-default-start-hour
  "Current render's first visible hour. Recomputed each open -- see
`my/cal--compute-hour-range'.")
(defvar my/cal-end-hour my/cal-default-end-hour
  "Current render's hour just past the last visible one (exclusive).")
(defvar my/cal-total-slots
  (* (- my/cal-default-end-hour my/cal-default-start-hour) my/cal-slots-per-hour))

(defvar my/cal-week-start nil
  "Midnight of the Sunday of the week currently displayed.")

(defvar my/cal--last-body-width nil
  "Window body width at last render; used to skip no-op resize refreshes.")
(defvar my/cal--last-body-height nil
  "Window body height at last render.")
(defvar my/cal--resize-timer nil
  "Debounce timer for window-size-change re-renders.")
(defvar my/cal--rendering nil
  "Non-nil while `my/cal-open' is rebuilding, to ignore nested resize fires.")

;; ---------------------------------------------------------------------
;; Faces
;; ---------------------------------------------------------------------

;; Solid backgrounds so timed blocks actually paint (inherit org-todo is
;; usually foreground-only → empty-looking "events" on the grid).
(defface my/cal-block-todo
  '((((class color) (min-colors 88) (background dark))
     :background "#5C3A32" :foreground "#FAFAF7" :weight bold)
    (((class color) (min-colors 88) (background light))
     :background "#E8C4B8" :foreground "#262624" :weight bold)
    (t :inherit org-todo :inverse-video t))
  "TODO event block.")
(defface my/cal-block-next
  '((((class color) (min-colors 88) (background dark))
     :background "#3A4A5C" :foreground "#FAFAF7" :weight bold)
    (((class color) (min-colors 88) (background light))
     :background "#C5D4E8" :foreground "#262624" :weight bold)
    (t :inherit highlight))
  "NEXT event block.")
(defface my/cal-block-waiting
  '((((class color) (min-colors 88) (background dark))
     :background "#5C5230" :foreground "#FAFAF7" :weight bold)
    (((class color) (min-colors 88) (background light))
     :background "#E8DDB0" :foreground "#262624" :weight bold)
    (t :inherit warning))
  "WAITING event block.")
(defface my/cal-block-done
  '((((class color) (min-colors 88) (background dark))
     :background "#3A4A3A" :foreground "#C2C0B6")
    (t :inherit org-done))
  "Fallback event block.")
(defface my/cal-grid-line '((t :inherit shadow)) "Grid separator lines.")
(defface my/cal-today-border '((t :inherit link :weight bold)) "Today's column separator.")
(defface my/cal-today-column '((t :inherit region)) "Today's column background tint.")
(defface my/cal-now-marker '((t :inherit link :weight bold)) "Current-time indicator.")
(defface my/cal-header '((t :inherit dashboard-navigator)) "Day-of-week header text.")

;; ---------------------------------------------------------------------
;; Time helpers
;; ---------------------------------------------------------------------

(defun my/cal--date-only (time)
  "TIME truncated to midnight of its day."
  (let ((d (decode-time time)))
    (encode-time 0 0 0 (nth 3 d) (nth 4 d) (nth 5 d))))

(defun my/cal--week-start (time)
  "Midnight of the Sunday on or before TIME."
  (let ((dow (nth 6 (decode-time time))))
    (my/cal--date-only (time-subtract time (days-to-time dow)))))

(defun my/cal--day-index (day week-start)
  "0-6 offset of DAY (a time value) from WEEK-START, or nil if outside the week."
  (let ((idx (round (/ (float-time (time-subtract (my/cal--date-only day) week-start)) 86400))))
    (and (>= idx 0) (< idx 7) idx)))

(defun my/cal--parse-time-range (ts-string)
  "Extract (START-MIN . END-MIN), minutes since midnight, from raw org
timestamp string TS-STRING (e.g. \"<2026-08-03 Mon 10:00-11:30>\"), or
nil if it has no time-of-day component (an all-day entry)."
  (when (and ts-string
             (string-match
              "\\([0-9]\\{1,2\\}\\):\\([0-9]\\{2\\}\\)\\(-\\([0-9]\\{1,2\\}\\):\\([0-9]\\{2\\}\\)\\)?"
              ts-string))
    (let* ((sh (string-to-number (match-string 1 ts-string)))
           (sm (string-to-number (match-string 2 ts-string)))
           (eh (match-string 4 ts-string))
           (em (match-string 5 ts-string))
           (start (+ (* sh 60) sm)))
      (cons start (if eh (+ (* (string-to-number eh) 60) (string-to-number em))
                    (+ start 60))))))

(defun my/cal--slot-index (minute)
  "Convert MINUTE (since midnight) to the grid row whose span contains
it, clamped to the visible range (`my/cal-total-slots' itself is a
valid result, used as an exclusive upper bound for an event's end
slot). `floor', not `round': a time is bucketed into the slot it
falls IN, not the slot boundary it's nearest to -- rounding could
push a time in the last few minutes of the visible range one slot
past the end of the grid entirely, which silently dropped the
current-time indicator whenever \"now\" landed in roughly the last
half-hour before `my/cal-end-hour'."
  (max 0 (min my/cal-total-slots
              (floor (/ (float (- minute (* my/cal-start-hour 60))) my/cal-slot-minutes)))))

(defun my/cal--now-subrow (now-minutes slot)
  "Within multi-line SLOT, which sub-row corresponds to NOW-MINUTES.
Gives the now-line a proportional position inside a tall slot instead
of always sitting under the whole half-hour block."
  (let* ((slot-start (+ (* my/cal-start-hour 60) (* slot my/cal-slot-minutes)))
         (into (max 0 (- now-minutes slot-start)))
         (frac (min 0.999 (/ (float into) my/cal-slot-minutes))))
    (min (1- my/cal-slot-height)
         (floor (* frac my/cal-slot-height)))))

(defun my/cal--valid-hhmm-p (s)
  (string-match-p "\\`[0-9]\\{1,2\\}:[0-9]\\{2\\}\\'" s))

(defun my/cal--shift-hhmm (hhmm minutes)
  "HHMM plus MINUTES, wrapping within a 24-hour clock."
  (let* ((parts (split-string hhmm ":"))
         (total (mod (+ (* (string-to-number (car parts)) 60)
                        (string-to-number (cadr parts))
                        minutes)
                     1440)))
    (format "%02d:%02d" (/ total 60) (% total 60))))

(defun my/cal--parse-duration (s)
  "Parse a duration token like \"30m\", \"1h\", \"1.5h\" into minutes.
Returns nil for unrecognized input."
  (cond
   ((string-match "\\`\\([0-9]+\\)m\\'" s)
    (string-to-number (match-string 1 s)))
   ((string-match "\\`\\([0-9]+\\(?:\\.[0-9]+\\)?\\)h\\'" s)
    (round (* 60 (string-to-number (match-string 1 s)))))
   (t nil)))

(defun my/cal--default-start-hhmm ()
  "Next whole hour from now, as HH:MM -- a sensible default for new events."
  (let* ((d (decode-time (current-time)))
         (h (nth 2 d))
         (m (nth 1 d))
         (next (if (zerop m) h (1+ h))))
    (format "%02d:00" (mod next 24))))

;; ---------------------------------------------------------------------
;; Data
;; ---------------------------------------------------------------------

(defun my/cal--entry-planning-string ()
  "SCHEDULED/DEADLINE for the heading at point.
Prefers `org-entry-get', then falls back to scanning the next few lines
(handles odd drawer/order layouts that confuse org's planner parser)."
  (or (org-entry-get nil "SCHEDULED")
      (org-entry-get nil "DEADLINE")
      (save-excursion
        (org-back-to-heading t)
        (forward-line 1)
        (let ((limit (save-excursion
                       (outline-next-heading)
                       (point)))
              (found nil))
          (while (and (not found) (< (point) limit))
            (cond
             ((looking-at
               "^[ \t]*\\(SCHEDULED\\|DEADLINE\\):[ \t]*\\(<[^>\n]+>\\)")
              (setq found (match-string-no-properties 2)))
             ((looking-at "^\\*+ ")
              (setq limit (point)))
             (t (forward-line 1))))
          found))))

(defun my/cal--ensure-file-buffer (file)
  "Visit FILE, reverting if the disk copy is newer than the buffer."
  (let ((buf (find-file-noselect file)))
    (with-current-buffer buf
      (when (and buffer-file-name
                 (file-exists-p buffer-file-name)
                 (not (verify-visited-file-modtime buf)))
        (revert-buffer t t t))
      buf)))

(defun my/cal-events (week-start)
  "Collect TODO/NEXT/WAITING entries scheduled within the 7 days from
WEEK-START, each as a plist with :state :title :day-index :range
:file :point. :range is (START-MIN . END-MIN) or nil for an all-day entry."
  (require 'org)
  (let (entries)
    ;; `t' expands directories listed in org-agenda-files.
    (dolist (file (org-agenda-files t))
      (when (and (stringp file)
                 (file-regular-p file)
                 (file-exists-p file))
        (with-current-buffer (my/cal--ensure-file-buffer file)
          (org-with-wide-buffer
           (goto-char (point-min))
           (while (re-search-forward org-heading-regexp nil t)
             (let* ((state (org-get-todo-state))
                    (ts-raw (my/cal--entry-planning-string)))
               (when (and (member state '("TODO" "NEXT" "WAITING")) ts-raw)
                 (let ((time (ignore-errors (org-time-string-to-time ts-raw))))
                   (when time
                     (let ((idx (my/cal--day-index time week-start)))
                       (when idx
                         (push (list :state state
                                     :title (org-get-heading t t t t)
                                     :day-index idx
                                     :range (my/cal--parse-time-range ts-raw)
                                     :file (buffer-file-name)
                                     :point (line-beginning-position))
                               entries))))))))))))
    (nreverse entries)))

;; ---------------------------------------------------------------------
;; Adding events
;; ---------------------------------------------------------------------

(defconst my/cal-repeat-options
  '("None" "+1d (daily)" "+1w (weekly)" "+2w (biweekly)" "+1m (monthly)" "+1y (yearly)"))

(defconst my/cal-duration-options
  '("30m" "1h" "1.5h" "2h" "3h" "Custom…"))

(defun my/cal--build-timestamp (date-time start end repeat)
  "Build an org active timestamp for DATE-TIME (a time value), with an
optional START-END time range and an optional REPEAT interval string."
  (let* ((date-str (format-time-string "%Y-%m-%d %a" date-time))
         (time-str (cond ((and start end) (format " %s-%s" start end))
                         (start (format " %s" start))
                         (t "")))
         (repeat-str (if repeat (format " %s" repeat) "")))
    (format "<%s%s%s>" date-str time-str repeat-str)))

(defun my/cal--insert-entry-under-heading (file heading title timestamp
                                               &optional description location)
  "In FILE, insert a new TODO with TITLE and SCHEDULED TIMESTAMP as a
child of the top-level HEADING, creating that heading first if it
doesn't exist yet -- so calendar-added entries land alongside
whatever the \"Today's Task\" capture template already files there,
not scattered at the raw end of the file.

Optional DESCRIPTION becomes the entry body; LOCATION is stored as an
org LOCATION property (Teams-style meeting metadata)."
  (with-current-buffer (find-file-noselect file)
    (goto-char (point-min))
    (if (re-search-forward (format "^\\* %s[ \t]*$" (regexp-quote heading)) nil t)
        (org-end-of-subtree t t)
      (goto-char (point-max))
      (unless (bolp) (insert "\n"))
      (insert (format "* %s\n" heading)))
    (unless (bolp) (insert "\n"))
    (insert (format "** TODO %s\n" title))
    ;; Planning lines MUST come immediately after the headline (before
    ;; any PROPERTIES drawer), or org-entry-get / the calendar ignore them.
    (insert (format "   SCHEDULED: %s\n" timestamp))
    (when (and location (not (string-empty-p (string-trim location))))
      (insert "   :PROPERTIES:\n")
      (insert (format "   :LOCATION: %s\n" (string-trim location)))
      (insert "   :END:\n"))
    (when (and description (not (string-empty-p (string-trim description))))
      (insert "\n   " (string-trim description) "\n"))
    (save-buffer)))

(defun my/cal-add-event ()
  "Add a scheduled TODO from a short Teams-style form.

Prompts, in order:
  1. Title (required)
  2. Date (org's reader — understands +3, fri, etc.)
  3. Start time (prefilled next hour; blank = all-day)
  4. Duration (when timed: 30m/1h/… or custom end)
  5. Description (optional — RET to skip)
  6. Location (optional — RET to skip)
  7. Repeat (default None)

Fewer yes/no detours than the old flow: empty time means all-day,
duration replaces a second free-typed end clock for the common case."
  (interactive)
  (require 'org)
  (let* ((title (string-trim (read-string "Title: ")))
         (_ (when (string-empty-p title) (user-error "Title required")))
         (date (org-read-date nil t nil "Date: "))
         (start (let ((s (string-trim
                          (read-string "Start (HH:MM, blank = all-day): "
                                       (my/cal--default-start-hhmm)))))
                  (cond ((string-empty-p s) nil)
                        ((my/cal--valid-hhmm-p s) s)
                        (t (user-error "Start time must be HH:MM")))))
         (end (when start
                (let* ((choice (completing-read "Duration: "
                                                my/cal-duration-options
                                                nil t "1h"))
                       (mins (my/cal--parse-duration choice)))
                  (if mins
                      (my/cal--shift-hhmm start mins)
                    (let* ((default (my/cal--shift-hhmm start 60))
                           (e (string-trim
                               (read-string
                                (format "End time (HH:MM, blank = %s): " default)))))
                      (cond ((string-empty-p e) default)
                            ((my/cal--valid-hhmm-p e) e)
                            (t (user-error "End time must be HH:MM"))))))))
         (description (read-string "Description (optional): "))
         (location (read-string "Location (optional): "))
         (repeat-choice (completing-read "Repeat: " my/cal-repeat-options nil t "None"))
         (repeat (unless (equal repeat-choice "None") (car (split-string repeat-choice))))
         (timestamp (my/cal--build-timestamp date start end repeat))
         (target (expand-file-name "todo.org" org-directory)))
    (my/cal--insert-entry-under-heading target "Tasks" title timestamp
                                         description location)
    (message "Added \"%s\" on %s%s"
             title
             (format-time-string "%Y-%m-%d (%a)" date)
             (if start (format " %s–%s" start end) " (all day)"))
    (my/cal-open)))

;; ---------------------------------------------------------------------
;; Grid
;; ---------------------------------------------------------------------

(defun my/cal--build-grid (timed-events)
  "7 x `my/cal-total-slots' grid; each cell nil or (:event E :first-row BOOL).
When events overlap the same day and slot, the first one placed wins
-- a deliberate simplification for a personal calendar, not a
scheduling tool."
  (let ((grid (make-vector 7 nil)))
    (dotimes (d 7) (aset grid d (make-vector my/cal-total-slots nil)))
    (dolist (ev timed-events)
      (let* ((day (plist-get ev :day-index))
             (range (plist-get ev :range)))
        (when range
          (let* ((day-vec (aref grid day))
                 (start-slot (my/cal--slot-index (car range)))
                 (end-slot (max (1+ start-slot) (my/cal--slot-index (cdr range)))))
            (cl-loop for s from start-slot below (min end-slot my/cal-total-slots)
                     unless (aref day-vec s)
                     do (aset day-vec s (list :event ev :first-row (= s start-slot))))))))
    grid))

(defun my/cal--event-face (state)
  (pcase state
    ("TODO" 'my/cal-block-todo)
    ("NEXT" 'my/cal-block-next)
    ("WAITING" 'my/cal-block-waiting)
    (_ 'my/cal-block-done)))

(defun my/cal--visit (file point)
  (find-file file)
  (goto-char point)
  (when (fboundp 'org-fold-show-context) (org-fold-show-context)))

(defun my/cal--clickable (str file point)
  (propertize str
              'follow-link t
              'pointer 'hand
              'keymap (let ((map (make-sparse-keymap)))
                        (define-key map (kbd "RET")
                          (lambda () (interactive) (my/cal--visit file point)))
                        (define-key map [mouse-1]
                          (lambda () (interactive) (my/cal--visit file point)))
                        map)))

(defun my/cal--event-block-string (event width show-title)
  "Render EVENT's cell line: title text when SHOW-TITLE, else a blank
same-colored fill -- together they read as one solid block, like
Outlook/Teams draw a meeting."
  (let* ((face (my/cal--event-face (plist-get event :state)))
         (title (or (plist-get event :title) ""))
         ;; Always paint a full-width colored cell; truncate title to fit.
         (body (if show-title
                   (truncate-string-to-width (concat " " title) width 0 ?\s t)
                 (make-string width ?\s)))
         (text (if (< (string-width body) width)
                   (concat body (make-string (- width (string-width body)) ?\s))
                 body)))
    (my/cal--clickable
     (propertize text 'face face 'font-lock-face face
                 'help-echo title)
     (plist-get event :file) (plist-get event :point))))

(defun my/cal--axis-label (slot now-slot)
  (let* ((minute (+ (* my/cal-start-hour 60) (* slot my/cal-slot-minutes)))
         (hour (/ minute 60))
         (on-hour (zerop (% minute 60)))
         (text (if on-hour (format "%02d:00" hour) ""))
         (is-now (eql slot now-slot)))
    (my/dash--fit
     (if is-now (propertize (concat "▸" text) 'face 'my/cal-now-marker) text)
     my/cal-axis-width)))

(defun my/cal--sep (is-today)
  (propertize "│" 'face (if is-today 'my/cal-today-border 'my/cal-grid-line)))

(defun my/cal--empty-cell (is-today)
  (propertize (make-string my/cal-day-width ?\s)
              'face (if is-today 'my/cal-today-column nil)))

(defun my/cal--now-line (today-index)
  "A subtle horizontal rule spanning the grid, with an accent-colored
dot exactly where it crosses today's column border -- this is what
actually reads as \"it is this moment, right now\"; the small arrow on
the axis label alone doesn't read as a timeline the way a line
crossing the grid does."
  (concat
   (make-string my/cal-axis-width ?\s)
   (mapconcat
    (lambda (d)
      (concat
       (if (eql d today-index)
           (propertize "●" 'face 'my/cal-now-marker)
         (propertize "┄" 'face 'my/cal-grid-line))
       (propertize (make-string my/cal-day-width ?┄) 'face 'my/cal-grid-line)))
    (number-sequence 0 6) "")))

(defun my/cal--insert-header (week-start today-index)
  (insert (make-string my/cal-axis-width ?\s))
  (dotimes (d 7)
    (let* ((day-time (time-add week-start (days-to-time d)))
           (is-today (eql d today-index))
           (name (format-time-string "%a" day-time))
           (num (format-time-string "%-d" day-time))
           (label (if is-today
                      (concat name " "
                              (my/dash--pill-string num
                                                     (my/dash--color 'dashboard-pill :background)
                                                     (my/dash--color 'dashboard-pill :foreground)
                                                     :font-size 12 :height 1.1 :padding 1))
                    (concat name " " num)))
           (pad (max 0 (- my/cal-day-width (round (my/dash--pixel-cols label))))))
      (insert (my/cal--sep is-today))
      (insert (propertize label 'face 'my/cal-header) (make-string pad ?\s))))
  (insert "\n"))

(defun my/cal--insert-all-day (all-day-events today-index)
  (let ((by-day (make-vector 7 nil)))
    (dolist (ev all-day-events)
      (push ev (aref by-day (plist-get ev :day-index))))
    (insert (my/dash--fit "All day" my/cal-axis-width))
    (dotimes (d 7)
      (let* ((evs (nreverse (aref by-day d)))
             (is-today (eql d today-index)))
        (insert (my/cal--sep is-today))
        (if (null evs)
            (insert (my/cal--empty-cell is-today))
          (let* ((first (car evs))
                 (extra (1- (length evs)))
                 (text (my/dash--fit
                        (concat " " (plist-get first :title)
                                (if (> extra 0) (format " +%d" extra) ""))
                        my/cal-day-width))
                 (face (my/cal--event-face (plist-get first :state))))
            (insert (my/cal--clickable (propertize text 'face face
                                                     'help-echo (plist-get first :title))
                                        (plist-get first :file) (plist-get first :point)))))))
    (insert "\n")))

(defun my/cal--insert-grid (grid today-index now-slot now-subrow)
  "Insert the timed grid. Each logical slot is `my/cal-slot-height' text
lines tall so the calendar claims vertical window space. NOW-SUBROW is
the line within NOW-SLOT after which the current-time indicator is
drawn (nil to skip)."
  (dotimes (slot my/cal-total-slots)
    (dotimes (row my/cal-slot-height)
      (insert (if (zerop row)
                  (my/cal--axis-label slot now-slot)
                (make-string my/cal-axis-width ?\s)))
      (dotimes (d 7)
        (let* ((is-today (eql d today-index))
               (cell (aref (aref grid d) slot)))
          (insert (my/cal--sep is-today))
          (insert (if cell
                      (my/cal--event-block-string
                       (plist-get cell :event) my/cal-day-width
                       (and (plist-get cell :first-row) (zerop row)))
                    (my/cal--empty-cell is-today)))))
      (insert "\n")
      (when (and (eql slot now-slot) (eql row now-subrow))
        (insert (my/cal--now-line today-index) "\n")))))

;; ---------------------------------------------------------------------
;; Layout
;; ---------------------------------------------------------------------

(defun my/cal--compute-dimensions ()
  "Recompute day-column width and lines-per-slot from the selected
window's actual size. Horizontal: fill available width (no artificial
ceiling — a previous max of 24 columns left a large empty margin on
wide frames). Vertical: grow each half-hour slot to multiple text
lines so the grid uses the window height instead of sitting as a
small band over a sea of blank buffer."
  (let* ((available (max 0 (- (window-body-width)
                              my/cal-axis-width
                              my/cal-side-margin)))
         (natural (1- (/ available 7))))
    (setq my/cal-day-width (max my/cal-min-day-width natural))
    (setq my/cal-width (+ my/cal-axis-width (* 7 (1+ my/cal-day-width)))))
  (let* ((slots (max 1 my/cal-total-slots))
         (available-h (max 1 (- (window-body-height) my/cal-chrome-lines)))
         (ideal (/ (float available-h) slots))
         ;; Integer floor alone leaves a half-empty frame whenever
         ;; available/slots is in (1, 2) -- the common case on a
         ;; normal monitor with a daytime hour range. Prefer 2 (or
         ;; more) when it only mildly overflows the window: a little
         ;; scrolling beats a large dead zone under the grid, which is
         ;; what the pre-overhaul calendar looked like on a tall frame.
         (h (cond
             ((>= ideal 2.0)
              (min my/cal-max-slot-height (floor ideal)))
             ((and (>= ideal 1.2)
                   (<= (* 2 slots) (floor (* available-h 1.3))))
              2)
             (t 1))))
    (setq my/cal-slot-height h))
  (setq my/cal--last-body-width (window-body-width)
        my/cal--last-body-height (window-body-height)))
(defun my/cal--compute-hour-range (today-in-view now-minutes timed-events)
  "Reset the visible hour range to the defaults, then widen it for:

1. Timed events in the displayed week that start before or end after
   the default window — so a 22:00 meeting is never clipped.
2. The current clock, when today is on screen — with padding so the
   now-indicator sits *inside* the grid with at least one full hour
   of labels past the current hour. Previously, a 21:54 \"now\" only
   bumped end-hour to 22, which still left no 22:00 label and jammed
   the indicator against the bottom edge of a 21:00-capped view.

Defaults stay compact for ordinary daytime browsing; the range only
grows when something actually needs the extra hours."
  (setq my/cal-start-hour my/cal-default-start-hour)
  (setq my/cal-end-hour my/cal-default-end-hour)
  (dolist (ev timed-events)
    (when-let ((range (plist-get ev :range)))
      (let ((sh (/ (car range) 60))
            ;; exclusive end hour: an event ending at 21:00 needs end=21
            ;; (last slot 20:30); ending at 21:01 needs end=22 so 21:00
            ;; is a real labeled row with room beneath it.
            (eh (max (1+ (/ (car range) 60))
                     (ceiling (/ (float (cdr range)) 60)))))
        (setq my/cal-start-hour (min my/cal-start-hour sh))
        (setq my/cal-end-hour (max my/cal-end-hour eh)))))
  (when today-in-view
    (let* ((now-h (/ now-minutes 60))
           ;; At least one hour before current hour (if possible) and
           ;; two hours of exclusive end past the current hour → for
           ;; 21:54, need-end=23 so labels include 21:00 and 22:00 and
           ;; the indicator has a slot of breathing room underneath.
           (need-start (max 0 (1- now-h)))
           (need-end (min 24 (+ now-h 2))))
      (setq my/cal-start-hour (min my/cal-start-hour need-start))
      (setq my/cal-end-hour (max my/cal-end-hour need-end))))
  (setq my/cal-start-hour (max 0 (min 23 my/cal-start-hour)))
  (setq my/cal-end-hour (max (1+ my/cal-start-hour) (min 24 my/cal-end-hour)))
  (setq my/cal-total-slots
        (* (- my/cal-end-hour my/cal-start-hour) my/cal-slots-per-hour)))

(defun my/cal--apply-alignment (start end)
  "Live, resize-responsive horizontal centering via a `line-prefix'
display spec -- see the equivalent note in init-dashboard.el for why
this is used instead of literal leading spaces.

When the grid already fills the window (`my/cal-width' ≈ body width)
centering is a no-op margin-wise; when the window is wider than the
clamped-minimum grid (tiny split), it still centers rather than
jamming into the corner."
  (let ((prefix (propertize " " 'display
                             `(space :align-to (- center ,(/ my/cal-width 2))))))
    (put-text-property start end 'line-prefix prefix)
    (put-text-property start end 'wrap-prefix prefix)))

;; ---------------------------------------------------------------------
;; Render + navigation
;; ---------------------------------------------------------------------

(defun my/cal-open ()
  "Build (or rebuild) the week-view calendar buffer."
  (interactive)
  (if my/cal--rendering
      ;; A nested call (e.g. resize mid-render) just requests a follow-up
      ;; pass; the outer unwind-protect will re-enter once.
      (setq my/cal--rendering 'again)
    (setq my/cal--rendering t)
    (unwind-protect
        (progn
          (unless my/cal-week-start
            (setq my/cal-week-start (my/cal--week-start (current-time))))
          (let* ((week-start my/cal-week-start)
                 (today (my/cal--date-only (current-time)))
                 (today-index (my/cal--day-index today week-start))
                 (now-decoded (decode-time (current-time)))
                 (now-minutes (+ (* (nth 2 now-decoded) 60) (nth 1 now-decoded)))
                 (events (my/cal-events week-start))
                 (timed (seq-filter (lambda (e) (plist-get e :range)) events))
                 (all-day (seq-remove (lambda (e) (plist-get e :range)) events)))
            (my/cal--compute-hour-range today-index now-minutes timed)
            (let* ((now-slot (and today-index (my/cal--slot-index now-minutes)))
                   ;; Clamp: if somehow still past the last slot, pin to last
                   (now-slot (and now-slot
                                  (min now-slot (1- my/cal-total-slots))))
                   (now-subrow (and now-slot
                                    (my/cal--now-subrow now-minutes now-slot)))
                   (grid (my/cal--build-grid timed))
                   (buf (get-buffer-create my/cal-buffer-name))
                   (win (or (get-buffer-window buf) (selected-window))))
              (with-selected-window win
                (with-current-buffer buf
                  (let ((inhibit-read-only t))
                    (my/cal--compute-dimensions)
                    (erase-buffer)
                    (insert (propertize
                             (format-time-string "%B %Y" week-start)
                             'face 'dashboard-banner-logo-title))
                    (insert (propertize
                             (format "   ·   week of %s   ·   %d event%s"
                                     (format-time-string "%b %-d" week-start)
                                     (length events)
                                     (if (= (length events) 1) "" "s"))
                             'face 'dashboard-no-items-face))
                    (insert "\n\n")
                    (my/cal--insert-header week-start today-index)
                    (my/cal--insert-all-day all-day today-index)
                    (insert "\n")
                    (my/cal--insert-grid grid today-index now-slot now-subrow)
                    (insert "\n")
                    (insert (propertize
                             "n next week   p previous week   t today   a add event   RET open entry   g refresh   q quit"
                             'face 'dashboard-no-items-face))
                    (insert "\n")
                    (my/cal--apply-alignment (point-min) (point-max))
                    (my/cal-mode)
                    (goto-char (point-min))))
                (switch-to-buffer buf)))))
      (let ((again (eq my/cal--rendering 'again)))
        (setq my/cal--rendering nil)
        (when again (my/cal-open))))))
(defun my/cal-next-week ()
  (interactive)
  (unless my/cal-week-start
    (setq my/cal-week-start (my/cal--week-start (current-time))))
  (setq my/cal-week-start (time-add my/cal-week-start (days-to-time 7)))
  (my/cal-open)
  (message "Week of %s  ·  %d event(s)"
           (format-time-string "%b %-d, %Y" my/cal-week-start)
           (length (my/cal-events my/cal-week-start))))

(defun my/cal-prev-week ()
  (interactive)
  (unless my/cal-week-start
    (setq my/cal-week-start (my/cal--week-start (current-time))))
  (setq my/cal-week-start (time-subtract my/cal-week-start (days-to-time 7)))
  (my/cal-open)
  (message "Week of %s  ·  %d event(s)"
           (format-time-string "%b %-d, %Y" my/cal-week-start)
           (length (my/cal-events my/cal-week-start))))

(defun my/cal-goto-week-of (time)
  "Jump calendar to the week containing TIME."
  (setq my/cal-week-start (my/cal--week-start time))
  (my/cal-open))

(defun my/cal-goto-today ()
  (interactive)
  (setq my/cal-week-start (my/cal--week-start (current-time)))
  (my/cal-open))

(defun my/cal--on-window-size-change (frame)
  "Debounced re-render when the calendar's window is resized so day
column widths and slot heights track the new geometry. Without this,
dimensions are frozen at whatever the window measured on the last
explicit open/refresh."
  (when-let ((win (get-buffer-window my/cal-buffer-name frame)))
    (let ((w (window-body-width win))
          (h (window-body-height win)))
      (unless (or my/cal--rendering
                  (and (eql w my/cal--last-body-width)
                       (eql h my/cal--last-body-height)))
        (when my/cal--resize-timer
          (cancel-timer my/cal--resize-timer))
        (setq my/cal--resize-timer
              (run-at-time 0.15 nil
                           (lambda ()
                             (setq my/cal--resize-timer nil)
                             (when (get-buffer-window my/cal-buffer-name)
                               (my/cal-open)))))))))

(define-derived-mode my/cal-mode special-mode "Calendar"
  "Major mode for the custom week-view calendar."
  (setq buffer-read-only t
        truncate-lines t
        cursor-type nil)
  (display-line-numbers-mode -1)
  ;; `evil-define-key', not plain `define-key': this buffer is in evil
  ;; normal state, and vanilla evil already claims n/p/t/a/g in normal
  ;; state (search-next, paste, find-char-to, append, the g-prefix
  ;; map) with higher precedence than a major-mode keymap. Plain
  ;; define-key bindings were being silently shadowed by those --
  ;; only "q" ever actually worked, by coincidence (evil doesn't bind
  ;; bare q in normal state). evil-define-key installs into evil's own
  ;; per-keymap override, which *does* take priority.
  (evil-define-key '(normal motion) my/cal-mode-map
    (kbd "n") #'my/cal-next-week
    (kbd "p") #'my/cal-prev-week
    (kbd "t") #'my/cal-goto-today
    (kbd "a") #'my/cal-add-event
    (kbd "g") #'my/cal-open
    (kbd "q") #'quit-window))

;; `window-size-change-functions' is frame-global (not buffer-local), so
;; register once and let the handler no-op unless *calendar* is showing.
(add-hook 'window-size-change-functions #'my/cal--on-window-size-change)

(evil-define-key 'normal 'global (kbd "<leader>o c") #'my/cal-open)

(with-eval-after-load 'which-key
  (which-key-add-key-based-replacements "SPC o c" "calendar"))

(provide 'init-calendar)
;;; init-calendar.el ends here
