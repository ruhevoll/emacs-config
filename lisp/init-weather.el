;;; init-weather.el --- Weekly forecast with day time-series -*- lexical-binding: t; -*-

;;; Commentary:
;; A hand-built weather view driven by the National Weather Service API
;; (api.weather.gov) -- free, no key, US coverage. Three endpoints are
;; composed into one UI:
;;
;;   /points/{lat},{lon}          -> grid + forecast URLs, place name
;;   .../forecast                 -> 7-day day/night periods (week strip)
;;   .../forecast/hourly          -> hourly temp / humidity / wind / PoP
;;   .../gridpoints/{wfo}/{x},{y} -> QPF, snow, ice, weather-type layers
;;
;; The buffer is a two-tier layout, Outlook/Teams-ish in the same spirit
;; as the custom calendar:
;;
;;   1. A week strip of day cards (high/low, condition, PoP, wind).
;;   2. A selected-day detail panel with ASCII/unicode time-series for
;;      temperature, humidity, wind (speed + direction), and precipitation
;;      (probability, type, quantitative amount).
;;
;; Charts are pure text + faces (block elements, wind arrows) so they
;; work without a graphical frame and stay batch-testable. Visual polish
;; comes from the Anthropic theme faces and the same box-drawing /
;; pill language as the dashboard and calendar.
;;
;; Process filters never rebuild the buffer directly -- they defer via
;; `run-at-time' (same lesson as the dashboard weather widget).

;;; Code:

(require 'cl-lib)
(require 'seq)
(require 'json)
(require 'parse-time)
;; Soft: modeline already pulls this in via init-ui, but weather should
;; still get icons if opened in isolation.
(require 'nerd-icons nil t)

;; ---------------------------------------------------------------------
;; Configuration
;; ---------------------------------------------------------------------

(defconst my/wx-buffer-name "*weather*")

(defcustom my/wx-latitude 40.9257
  "Latitude for the NWS points lookup (decimal degrees)."
  :type 'float :group 'my-weather)

(defcustom my/wx-longitude -73.1409
  "Longitude for the NWS points lookup (decimal degrees)."
  :type 'float :group 'my-weather)

(defcustom my/wx-location-name "Stony Brook, NY"
  "Human-readable place label shown in the weather header.
Updated from the NWS relativeLocation when a fetch succeeds, if the
API returns one."
  :type 'string :group 'my-weather)

(defcustom my/wx-user-agent "emacs-dsch-config (personal weather; contact: local)"
  "User-Agent sent to api.weather.gov (required by NWS)."
  :type 'string :group 'my-weather)

(defcustom my/wx-refresh-seconds 1800
  "How often to re-fetch forecast data, in seconds."
  :type 'integer :group 'my-weather)

(defcustom my/wx-units 'imperial
  "Display units: `imperial' (F, mph, in) or `metric' (C, km/h, mm)."
  :type '(choice (const imperial) (const metric))
  :group 'my-weather)

(defgroup my-weather nil
  "Custom week-view weather component."
  :group 'applications)

;; ---------------------------------------------------------------------
;; State
;; ---------------------------------------------------------------------

(defvar my/wx--points nil
  "Alist from the last successful /points response properties.")
(defvar my/wx--forecast-periods nil
  "List of daily period alists from /forecast.")
(defvar my/wx--hourly-periods nil
  "List of hourly period alists from /forecast/hourly.")
(defvar my/wx--grid nil
  "Alist of gridpoint series we care about (QPF, snow, ice, weather).")
(defvar my/wx--days nil
  "Parsed list of day plists for the week strip. See `my/wx--build-days'.")
(defvar my/wx--selected 0
  "Index into `my/wx--days' for the detail panel.")
(defvar my/wx--status "idle"
  "Status string: idle, loading, ready, error:....")
(defvar my/wx--updated-at nil
  "Time of last successful full fetch.")
(defvar my/wx--fetch-token 0
  "Monotonic token so stale async replies are ignored.")
(defvar my/wx--pending 0
  "In-flight sub-fetches remaining for the current token.")
(defvar my/wx--refresh-timer nil)
(defvar my/wx--width 100
  "Current render width in columns.")
(defvar my/wx--day-card-width 12
  "Width of one day card in the week strip.")
(defvar my/wx--show-detail t
  "When non-nil, show the full NWS narrative under the day hero.
Defaults on; toggle with `my/wx-toggle-detail' (d).")
(defvar my/wx--label-col 12
  "Fixed width of the left label column on chart rows.")
(defvar my/wx--bar-rows 3
  "Vertical rows used for each hourly bar chart (taller = less cramped).")

;; ---------------------------------------------------------------------
;; Faces
;; ---------------------------------------------------------------------

(defface my/wx-header
  '((t :inherit dashboard-banner-logo-title))
  "Weather buffer title.")

(defface my/wx-muted
  '((t :inherit dashboard-no-items-face))
  "Secondary weather text.")

(defface my/wx-card-border
  '((t :inherit dashboard-card-border))
  "Box-drawing around day cards and panels.")

(defface my/wx-day-name
  '((t :inherit my/cal-header))
  "Day-of-week label on a week-strip card.")

(defface my/wx-day-selected
  '((t :inherit link :weight bold))
  "Selected day card chrome.")

(defface my/wx-temp-high
  '((t :inherit success :weight bold))
  "Daily high temperature.")

(defface my/wx-temp-low
  '((t :inherit dashboard-no-items-face))
  "Daily low temperature.")

(defface my/wx-series-temp
  '((t :inherit link :weight bold))
  "Temperature sparkline blocks.")

(defface my/wx-series-humidity
  '((t :inherit font-lock-function-name-face))
  "Humidity sparkline blocks.")

(defface my/wx-series-wind
  '((t :inherit font-lock-comment-face :slant normal))
  "Wind speed sparkline / arrows.")

(defface my/wx-series-precip
  '((t :inherit font-lock-function-name-face :weight bold))
  "Precipitation probability / rain.")

(defface my/wx-series-snow
  '((t :inherit font-lock-string-face))
  "Snow amount series.")

(defface my/wx-series-ice
  '((t :inherit font-lock-keyword-face))
  "Ice amount series.")

(defface my/wx-section
  '((t :inherit dashboard-navigator :weight bold))
  "Section titles inside the day detail panel.")

(defface my/wx-pop-warn
  '((t :inherit warning))
  "Elevated precipitation probability.")

(defface my/wx-metric
  '((t :inherit dashboard-no-items-face))
  "Inline metric chips in the day hero (wind, PoP, humidity).")

(defface my/wx-hero
  '((t :inherit default :weight bold :height 1.1))
  "Selected-day condition line under the date.")

(defface my/wx-rule
  '((t :inherit dashboard-card-border))
  "Horizontal rule characters for section dividers.")

(defface my/wx-icon-clear
  '((t :inherit link :weight normal))
  "Icon: clear / sunny / fair.")

(defface my/wx-icon-partly
  '((t :inherit font-lock-function-name-face :weight normal))
  "Icon: partly cloudy.")

(defface my/wx-icon-cloudy
  '((t :inherit shadow :weight normal))
  "Icon: cloudy / overcast.")

(defface my/wx-icon-rain
  '((t :inherit font-lock-function-name-face :weight bold))
  "Icon: rain / showers.")

(defface my/wx-icon-storm
  '((t :inherit warning :weight bold))
  "Icon: thunder / storms.")

(defface my/wx-icon-snow
  '((t :inherit default :weight normal))
  "Icon: snow.")

(defface my/wx-icon-fog
  '((t :inherit shadow :slant italic))
  "Icon: fog / haze.")

(defface my/wx-icon-wind
  '((t :inherit font-lock-comment-face :slant normal))
  "Icon: windy.")

;; ---------------------------------------------------------------------
;; Small helpers
;; ---------------------------------------------------------------------

(defun my/wx--color (face attr)
  (if (facep face)
      (face-attribute face attr nil 'default)
    (face-attribute 'default attr nil t)))

(defun my/wx--fit (s width)
  (truncate-string-to-width (or s "") width 0 ?\s t))

(defun my/wx--alist-get (key alist &optional default)
  "Like `alist-get' but KEY may be a string or symbol (JSON is messy)."
  (or (alist-get key alist nil nil (if (stringp key) #'equal #'eq))
      (alist-get (if (stringp key) (intern key) (symbol-name key))
                 alist nil nil (if (stringp key) #'eq #'equal))
      default))

(defun my/wx--json-get (obj &rest keys)
  "Walk nested alists/hash-tables with KEYS (symbols or strings)."
  (let ((cur obj))
    (dolist (k keys cur)
      (setq cur
            (cond
             ((null cur) nil)
             ((hash-table-p cur) (or (gethash k cur)
                                     (gethash (symbol-name k) cur)
                                     (and (stringp k) (gethash (intern k) cur))))
             ((listp cur) (my/wx--alist-get k cur))
             (t nil))))))

(defun my/wx--num (x)
  "Coerce X (number, numeric string, or nil) to a float-or-nil."
  (cond ((null x) nil)
        ((numberp x) (float x))
        ((stringp x)
         (when (string-match "\\(-?[0-9]+\\(?:\\.[0-9]+\\)?\\)" x)
           (string-to-number (match-string 1 x))))
        (t nil)))

(defun my/wx--qty-value (obj)
  "Extract numeric :value from an NWS quantitative object, or nil."
  (when obj
    (my/wx--num (or (my/wx--json-get obj 'value)
                    (my/wx--json-get obj "value")))))

(defun my/wx--parse-iso (s)
  "Parse an ISO-8601 timestamp, ignoring a trailing /duration if present."
  (when (and s (stringp s))
    (let ((base (car (split-string s "/"))))
      (ignore-errors (parse-iso8601-time-string base)))))

(defun my/wx--local-date (time)
  "Return (YEAR MONTH DAY) in the local timezone for TIME."
  (let ((d (decode-time time)))
    (list (nth 5 d) (nth 4 d) (nth 3 d))))

(defun my/wx--same-date-p (time y m d)
  (equal (my/wx--local-date time) (list y m d)))

(defun my/wx--hour (time)
  (nth 2 (decode-time time)))

(defun my/wx--format-hour (time)
  (format-time-string "%H" time))

(defun my/wx--c-to-f (c)
  (when c (+ (* c 1.8) 32.0)))

(defun my/wx--kmh-to-mph (k)
  (when k (* k 0.621371)))

(defun my/wx--mm-to-in (mm)
  (when mm (/ mm 25.4)))

(defun my/wx--temp-unit ()
  (if (eq my/wx-units 'metric) "°C" "°F"))

(defun my/wx--wind-unit ()
  (if (eq my/wx-units 'metric) "km/h" "mph"))

(defun my/wx--precip-unit ()
  (if (eq my/wx-units 'metric) "mm" "in"))

(defun my/wx--display-temp (f-or-c-from-hourly)
  "Hourly NWS periods already use the office's unit (F in the US).
Pass through for imperial; convert F→C for metric display."
  (when f-or-c-from-hourly
    (if (eq my/wx-units 'metric)
        (/ (- f-or-c-from-hourly 32.0) 1.8)
      f-or-c-from-hourly)))

(defun my/wx--display-wind-mph-string (wind-str)
  "Parse an NWS wind string like \"5 to 10 mph\" and re-unit if needed."
  (let* ((nums (my/wx--wind-nums wind-str))
         (lo (car nums))
         (hi (cdr nums)))
    (cond
     ((null lo) (or wind-str "—"))
     ((eq my/wx-units 'metric)
      (if hi
          (format "%.0f–%.0f %s" (* lo 1.60934) (* hi 1.60934) (my/wx--wind-unit))
        (format "%.0f %s" (* lo 1.60934) (my/wx--wind-unit))))
     (t (if hi
            (format "%.0f–%.0f %s" lo hi (my/wx--wind-unit))
          (format "%.0f %s" lo (my/wx--wind-unit)))))))

(defun my/wx--wind-nums (wind-str)
  "Return (LO . HI) mph numbers from WIND-STR, HI may equal LO."
  (when (and wind-str (stringp wind-str))
    (let (vals)
      (let ((start 0))
        (while (string-match "\\([0-9]+\\)" wind-str start)
          (push (string-to-number (match-string 1 wind-str)) vals)
          (setq start (match-end 0))))
      (setq vals (nreverse vals))
      (cond ((null vals) nil)
            ((null (cdr vals)) (cons (car vals) (car vals)))
            (t (cons (car vals) (cadr vals)))))))

(defun my/wx--wind-arrow (dir)
  "Compass DIR (N, NNE, SW, …) → a single arrow glyph."
  (pcase (and dir (upcase dir))
    ((or "N" "NORTH") "↑")
    ((or "NNE" "NE" "ENE") "↗")
    ((or "E" "EAST") "→")
    ((or "ESE" "SE" "SSE") "↘")
    ((or "S" "SOUTH") "↓")
    ((or "SSW" "SW" "WSW") "↙")
    ((or "W" "WEST") "←")
    ((or "WNW" "NW" "NNW") "↖")
    (_ "·")))

(defun my/wx--forecast-clause (short)
  "Prefer the trailing clause when NWS writes \"A then B\"."
  (let ((clause (or short "")))
    (if (string-match " then " clause)
        (substring clause (match-end 0))
      clause)))

(defun my/wx--condition-kind (short)
  "Canonical condition symbol for SHORT forecast text.
Symbols: storms rain snow ice fog haze cloudy partly clear wind unknown."
  (let ((s (downcase (my/wx--forecast-clause short))))
    (cond
     ;; Include bare "storm(s)" so card labels from short-cond match too.
     ((string-match-p "thunder\\|t-storm\\|storms?" s) 'storms)
     ((string-match-p "blizzard" s) 'snow)
     ((string-match-p "snow\\|flurries" s) 'snow)
     ((string-match-p "sleet\\|freezing\\|ice\\|hail" s) 'ice)
     ((string-match-p "rain\\|shower\\|drizzle\\|pouring" s) 'rain)
     ((string-match-p "fog\\|mist" s) 'fog)
     ((string-match-p "haze\\|smoke" s) 'haze)
     ((string-match-p "overcast\\|mostly cloudy" s) 'cloudy)
     ((string-match-p "partly\\|fair" s) 'partly)
     ((string-match-p "mostly sunny\\|mostly clear\\|sunny\\|clear" s) 'clear)
     ((string-match-p "cloud" s) 'cloudy)
     ((string-match-p "wind" s) 'wind)
     (t 'unknown))))

(defun my/wx--condition-glyph (short)
  "Single-column condition mark for card cells.
ASCII / simple geometry only — every character here MUST have
`string-width' 1 and paint in one monospace cell. No nerd-icons,
no emoji, no wide punctuation (project rule + layout safety)."
  (pcase (my/wx--condition-kind short)
    ('storms "!")
    ('snow   "*")
    ('ice    "+")
    ('rain   "/")
    ('fog    "=")
    ('haze   "~")
    ('cloudy "o")
    ('partly "c")
    ('clear  "O")
    ('wind   "~")
    (_       ".")))

(defun my/wx--icon-face (kind)
  (pcase kind
    ('storms 'my/wx-icon-storm)
    ('rain   'my/wx-icon-rain)
    ('snow   'my/wx-icon-snow)
    ('ice    'my/wx-icon-snow)
    ('fog    'my/wx-icon-fog)
    ('haze   'my/wx-icon-fog)
    ('cloudy 'my/wx-icon-cloudy)
    ('partly 'my/wx-icon-partly)
    ('clear  'my/wx-icon-clear)
    ('wind   'my/wx-icon-wind)
    (_       'my/wx-muted)))

(defun my/wx--nerd-icon-name (kind)
  "Material Design weather icon name for KIND, or nil."
  (pcase kind
    ('storms "nf-md-weather_lightning_rainy")
    ('rain   "nf-md-weather_rainy")
    ('snow   "nf-md-weather_snowy")
    ('ice    "nf-md-weather_hail")
    ('fog    "nf-md-weather_fog")
    ('haze   "nf-md-weather_fog")
    ('cloudy "nf-md-weather_cloudy")
    ('partly "nf-md-weather_partly_cloudy")
    ('clear  "nf-md-weather_sunny")
    ('wind   "nf-md-weather_windy")
    (_       "nf-md-weather_cloudy")))

(defun my/wx--condition-icon (short &optional height)
  "Graphical condition icon for SHORT forecast.

Prefers `nerd-icons' Material weather glyphs (same family as the
modeline). Falls back to a simple unicode symbol if the package or
font isn't available. HEIGHT scales the nerd-icon face (default 1.0).

Keep HEIGHT at 1.0 inside box-drawn cards — larger heights make the
glyph paint outside the cell and the borders look like they \"pop\".
No emoji — project aesthetic rule."
  (let* ((kind (my/wx--condition-kind short))
         (face (my/wx--icon-face kind))
         (h (or height 1.0))
         (nerd
          (when (fboundp 'nerd-icons-mdicon)
            (ignore-errors
              (let ((name (my/wx--nerd-icon-name kind)))
                (and name
                     (nerd-icons-mdicon name :face face :height h)))))))
    (or nerd
        (propertize (my/wx--condition-glyph short)
                    'face `(:inherit ,face :height ,h)))))

(defun my/wx--short-cond (short)
  "One friendly word for a day card — pairs with `my/wx--condition-icon'.
Prefer the trailing clause when NWS writes \"A then B\" (e.g. fog then
partly sunny → Partly), since the daytime outlook is what you care about."
  (let* ((clause (my/wx--forecast-clause short))
         (s (downcase clause)))
    (pcase (my/wx--condition-kind short)
      ('storms "Storms")
      ('snow   (if (string-match-p "blizzard" s) "Blizzard" "Snow"))
      ('ice    "Ice")
      ('rain   "Rain")
      ('fog    "Fog")
      ('haze   "Haze")
      ('cloudy (if (string-match-p "overcast" s) "Overcast" "Cloudy"))
      ('partly "Partly")
      ('clear  (if (string-match-p "fair\\|mostly" s) "Fair" "Clear"))
      ('wind   "Windy")
      (_
       (let* ((first (car (split-string clause "[,.]" t "[ \t]+"))))
         (if (and first (<= (length first) 10)) first "—"))))))

(defun my/wx--humanize-wx-type (raw)
  "Pretty-print a grid weather type string into a short phrase.
Never leave snake_case or broken backrefs in the UI."
  (when (and raw (not (string-empty-p (format "%s" raw))))
    (let* ((s (replace-regexp-in-string "_" " " (format "%s" raw)))
           (s (replace-regexp-in-string "  +" " " s))
           (s (downcase (string-trim s)))
           ;; coverage words → natural English
           (s (replace-regexp-in-string "\\`slight chance " "slight chance of " s))
           (s (replace-regexp-in-string "\\`chance " "chance of " s))
           (s (replace-regexp-in-string "\\`likely " "likely " s))
           (s (replace-regexp-in-string "\\`definite " "" s))
           (s (replace-regexp-in-string "\\`occasional " "occasional " s))
           (s (replace-regexp-in-string "\\`patchy " "patchy " s))
           ;; de-noise: "moderate rain showers" is enough
           (s (replace-regexp-in-string " rain showers" " showers" s))
           (s (replace-regexp-in-string " thunderstorms" " thunder" s)))
      (capitalize (string-trim s)))))

(defun my/wx--dominant-wind-dir (dirs)
  "Most common non-nil wind direction in DIRS."
  (let ((counts (make-hash-table :test 'equal))
        best best-n)
    (dolist (d dirs)
      (when (and d (not (string-empty-p d)))
        (puthash d (1+ (gethash d counts 0)) counts)))
    (maphash (lambda (k v)
               (when (or (null best-n) (> v best-n))
                 (setq best k best-n v)))
             counts)
    best))

(defun my/wx--precip-narrative (hours date)
  "A short, inviting precip summary — not a raw hourly dump."
  (let* ((wet (cl-loop for h in hours
                       when (let ((p (plist-get h :pop))
                                  (q (plist-get h :qpf-mm))
                                  (w (plist-get h :wx-type)))
                              (or (and p (>= p 40))
                                  (and q (> q 0.1))
                                  (and w (not (string-match-p "\\`null\\'\\|\\`nil\\'"
                                                              (format "%s" w))))))
                       collect h))
         (day-qpf (and date (my/wx--day-qpf-total-mm date)))
         (type-counts (make-hash-table :test 'equal))
         (thunder (seq-some (lambda (h)
                              (let ((s (concat (or (plist-get h :wx-type) "")
                                               " "
                                               (or (plist-get h :short) ""))))
                                (string-match-p "thunder" (downcase s))))
                            hours)))
    (dolist (h wet)
      (let ((wtype (my/wx--humanize-wx-type (plist-get h :wx-type))))
        (when (and wtype (> (length wtype) 0))
          (puthash wtype (1+ (gethash wtype type-counts 0)) type-counts))))
    (cond
     ((and (null wet) (or (null day-qpf) (<= day-qpf 0)))
      (propertize "No precipitation expected." 'face 'my/wx-muted))
     (t
      (let* ((start-h (if wet (plist-get (car wet) :hour) nil))
             (end-h (if wet (plist-get (car (last wet)) :hour) nil))
             (window (cond
                      ((null start-h) nil)
                      ((= start-h end-h) (format "around %02d:00" start-h))
                      (t (format "%02d:00–%02d:00" start-h end-h))))
             ;; Pick the single most common humanized type, not a mashup.
             (best-type
              (let (best best-n)
                (maphash (lambda (k v)
                           (when (or (null best-n) (> v best-n))
                             (setq best k best-n v)))
                         type-counts)
                best))
             (kind (or best-type
                       (and wet (my/wx--short-cond (plist-get (car wet) :short)))
                       "Precipitation"))
             (amt (and day-qpf (> day-qpf 0)
                       (my/wx--precip-display day-qpf)))
             (has-thunder-in-kind
              (and kind (string-match-p "thunder" (downcase kind))))
             (parts (delq nil
                          (list (if window (format "%s, %s" kind window) kind)
                                (and thunder (not has-thunder-in-kind)
                                     "thunder possible")
                                (and amt (format "~%s total" amt))))))
        (propertize (mapconcat #'identity parts "  ·  ") 'face 'my/wx-muted))))))

;; ---------------------------------------------------------------------
;; Sparklines / series rendering
;; ---------------------------------------------------------------------

(defconst my/wx--blocks [" " "▁" "▂" "▃" "▄" "▅" "▆" "▇" "█"])

(defun my/wx--spark (values width &optional face zero-is-blank fixed-lo fixed-hi)
  "Render VALUES as a WIDTH-wide single-row sparkline of block elements.
Nil values become blank. When ZERO-IS-BLANK, exact zeros also blank
(useful for precip amount so dry hours stay empty).

FIXED-LO / FIXED-HI, when both non-nil, pin the vertical scale (e.g.
0–100 for percentages) so a 3% PoP day doesn't paint a full-height
bar just because every sample is small.

Prefer `my/wx--bar-panel' for the main hourly UI — this is kept for
compact one-liners and tests."
  (let* ((vals (seq-filter #'identity values))
         (lo (if (and fixed-lo fixed-hi) (float fixed-lo)
               (if vals (apply #'min vals) 0.0)))
         (hi (if (and fixed-lo fixed-hi) (float fixed-hi)
               (if vals (apply #'max vals) 1.0)))
         (span (max 1e-6 (- hi lo)))
         (n (length values))
         (out nil))
    (dotimes (i width)
      (let* ((idx (if (<= n 1) 0 (floor (* i (/ (float (1- n)) (max 1 (1- width)))))))
             (v (nth (min idx (1- n)) values))
             (ch (cond
                  ((null v) " ")
                  ((and zero-is-blank (<= v 0.0)) " ")
                  (t
                   (let* ((norm (/ (- (min hi (max lo v)) lo) span))
                          (level (max 1 (min 8 (1+ (round (* norm 7)))))))
                     (aref my/wx--blocks level))))))
        (push (if face (propertize ch 'face face) ch) out)))
    (apply #'concat (nreverse out))))

(defun my/wx--bar-levels (values &optional zero-is-blank fixed-lo fixed-hi rows)
  "Normalize VALUES to integer bar heights 0..ROWS.
Preserves one sample per input point (no aggressive resample) so each
forecast hour keeps its own column."
  (let* ((rows (or rows my/wx--bar-rows))
         (vals (delq nil (mapcar #'identity values)))
         (lo (if (and fixed-lo fixed-hi) (float fixed-lo)
               (if vals (apply #'min vals) 0.0)))
         (hi (if (and fixed-lo fixed-hi) (float fixed-hi)
               (if vals (apply #'max vals) 1.0)))
         (span (max 1e-6 (- hi lo))))
    (mapcar
     (lambda (v)
       (cond
        ((null v) 0)
        ((and (numberp v) (<= v 0.0) (or zero-is-blank fixed-lo)) 0)
        (t
         (let* ((norm (/ (- (min hi (max lo (float v))) lo) span))
                (lvl (round (* norm rows))))
           ;; Non-zero samples get at least one row so the hour reads.
           (if (and (numberp v) (> v 0) (zerop lvl))
               1
             (max 0 (min rows lvl)))))))
     values)))

(defun my/wx--bar-panel (values face &optional zero-is-blank fixed-lo fixed-hi)
  "Taller, airier bar chart for hourly VALUES.

Returns a plist:
  :rows   list of propertized strings (top → bottom), spaced columns
  :width  total character width (for aligning the hour axis)

Each hour is one bar column separated by a space so the chart breathes
instead of a solid crammed sparkline."
  (let* ((rows my/wx--bar-rows)
         (levels (my/wx--bar-levels values zero-is-blank fixed-lo fixed-hi rows))
         (n (length levels))
         (lines nil))
    ;; Build top→bottom rows.
    (dotimes (r rows)
      (let* ((need (- rows r))           ; height threshold for this row
             (chars nil))
        (dotimes (i n)
          (let* ((lvl (nth i levels))
                 (ch (if (>= lvl need)
                         (propertize "█" 'face face)
                       " ")))
            (push ch chars)
            ;; Spacer between hours (not after last).
            (when (< i (1- n))
              (push " " chars))))
        (push (apply #'concat (nreverse chars)) lines)))
    (list :rows (nreverse lines)
          :width (if (zerop n) 0 (1- (* n 2))))))

(defun my/wx--resample (values width)
  "Resample a list of numbers to WIDTH points (nearest-neighbor)."
  (let ((n (length values)))
    (if (or (<= n 0) (<= width 0))
        ()
      (cl-loop for i from 0 below width
               collect (nth (min (1- n)
                                 (floor (* i (/ (float (1- n)) (max 1 (1- width))))))
                            values)))))

(defun my/wx--hour-axis (hours width)
  "Compact hour labels under a WIDTH sparkline for HOURS (list of ints).
Only label 00/06/12/18 (and the last hour if useful) so the axis stays
calm; labels that would run past WIDTH are left-shifted to fit."
  (let* ((n (length hours))
         (marks (make-vector width ?\s)))
    (when (> n 0)
      (dotimes (i n)
        (let ((h (nth i hours)))
          (when (and h (or (memq h '(0 6 12 18))
                           (and (= i (1- n)) (>= h 21))))
            (let* ((pos (if (<= n 1) 0
                          (floor (* i (/ (float (1- width)) (max 1 (1- n)))))))
                   (lab (format "%02d" h))
                   (pos (min pos (max 0 (- width (length lab))))))
              (dotimes (k (length lab))
                (aset marks (+ pos k) (aref lab k))))))))
    (propertize (apply #'string (append marks nil)) 'face 'my/wx-muted)))

;; ---------------------------------------------------------------------
;; Grid series expansion (ISO duration buckets → hourly samples)
;; ---------------------------------------------------------------------

(defun my/wx--parse-iso-duration-hours (dur)
  "Parse a duration like PT3H, P1DT13H, PT6H into hours (float)."
  (when (and dur (string-match "\\`P\\(?:\\([0-9]+\\)D\\)?\\(?:T\\(?:\\([0-9]+\\)H\\)?\\(?:\\([0-9]+\\)M\\)?\\)?\\'" dur))
    (let ((days (if (match-string 1 dur) (string-to-number (match-string 1 dur)) 0))
          (hrs  (if (match-string 2 dur) (string-to-number (match-string 2 dur)) 0))
          (mins (if (match-string 3 dur) (string-to-number (match-string 3 dur)) 0)))
      (+ (* days 24.0) hrs (/ mins 60.0)))))

(defun my/wx--expand-grid-values (series)
  "Expand an NWS grid SERIES alist ({uom, values:[{validTime,value}]})
into a hash table keyed by local date-hour integer YYYYMMDDHH → value.
Multi-hour buckets stamp the same value across covered hours so day
filtering is easy; QPF is a bucket total repeated (not split)."
  (let ((table (make-hash-table :test 'eql))
        (vals (and series
                   (or (my/wx--json-get series 'values)
                       (my/wx--json-get series "values")))))
    (dolist (entry (or vals ()))
      (let* ((vt (or (my/wx--json-get entry 'validTime)
                     (my/wx--json-get entry "validTime")))
             (raw (or (my/wx--json-get entry 'value)
                      (my/wx--json-get entry "value")))
             (parts (and vt (split-string vt "/")))
             (start (and parts (my/wx--parse-iso (car parts))))
             (hours (if (cdr parts)
                        (max 1 (ceiling (my/wx--parse-iso-duration-hours (cadr parts))))
                      1)))
        (when start
          (dotimes (i hours)
            (let* ((t0 (time-add start (seconds-to-time (* i 3600))))
                   (d (decode-time t0))
                   (key (+ (* (nth 5 d) 1000000)
                           (* (nth 4 d) 10000)
                           (* (nth 3 d) 100)
                           (nth 2 d))))
              (puthash key raw table))))))
    table))

(defun my/wx--hour-key (time)
  (let ((d (decode-time time)))
    (+ (* (nth 5 d) 1000000)
       (* (nth 4 d) 10000)
       (* (nth 3 d) 100)
       (nth 2 d))))

(defun my/wx--weather-type-at (table time)
  "Best non-nil weather type string from expanded weather grid TABLE."
  (let ((raw (gethash (my/wx--hour-key time) table)))
    (cond
     ((null raw) nil)
     ((listp raw)
      (let (types)
        (dolist (entry raw)
          (let ((w (or (my/wx--json-get entry 'weather)
                       (my/wx--json-get entry "weather")))
                (cov (or (my/wx--json-get entry 'coverage)
                         (my/wx--json-get entry "coverage")))
                (int (or (my/wx--json-get entry 'intensity)
                         (my/wx--json-get entry "intensity"))))
            (when (and w (not (eq w :null)) (not (equal w "null")))
              (push (string-join
                     (delq nil (list
                                (and cov (not (eq cov :null)) (symbol-name-or-string cov))
                                (and int (not (eq int :null)) (symbol-name-or-string int))
                                (symbol-name-or-string w)))
                     " ")
                    types))))
        (when types (mapconcat #'identity (nreverse types) ", "))))
     (t nil))))

(defun symbol-name-or-string (x)
  (cond ((stringp x) x)
        ((symbolp x) (symbol-name x))
        (t (format "%s" x))))

;; ---------------------------------------------------------------------
;; Parsing: periods → day plists + hourly series
;; ---------------------------------------------------------------------

(defun my/wx--period-start (p)
  (my/wx--parse-iso (or (my/wx--json-get p 'startTime)
                        (my/wx--json-get p "startTime"))))

(defun my/wx--build-days (forecast-periods)
  "Collapse NWS day/night FORECAST-PERIODS into one plist per calendar day.
Each plist: :date :label :high :low :pop :wind :wind-dir :short :detail
:is-today :glyph"
  (let ((by-date (make-hash-table :test 'equal))
        (order nil)
        (today (my/wx--local-date (current-time))))
    (dolist (p forecast-periods)
      (let* ((start (my/wx--period-start p))
             (date (and start (my/wx--local-date start))))
        (when date
          (unless (gethash date by-date)
            (push date order)
            (puthash date (list :date date
                                :high nil :low nil
                                :pop 0 :wind nil :wind-dir nil
                                :short nil :detail nil
                                :day-name nil)
                     by-date))
          (let* ((pl (gethash date by-date))
                 (temp (my/wx--num (or (my/wx--json-get p 'temperature)
                                       (my/wx--json-get p "temperature"))))
                 (daytime (let ((v (or (my/wx--json-get p 'isDaytime)
                                       (my/wx--json-get p "isDaytime"))))
                            (or (eq v t) (eq v :true) (equal v t))))
                 (pop (or (my/wx--qty-value
                           (or (my/wx--json-get p 'probabilityOfPrecipitation)
                               (my/wx--json-get p "probabilityOfPrecipitation")))
                          0))
                 (wind (or (my/wx--json-get p 'windSpeed)
                           (my/wx--json-get p "windSpeed")))
                 (wdir (or (my/wx--json-get p 'windDirection)
                           (my/wx--json-get p "windDirection")))
                 (short (or (my/wx--json-get p 'shortForecast)
                            (my/wx--json-get p "shortForecast")))
                 (detail (or (my/wx--json-get p 'detailedForecast)
                             (my/wx--json-get p "detailedForecast")))
                 (name (or (my/wx--json-get p 'name)
                           (my/wx--json-get p "name"))))
            (when temp
              (setq pl (if daytime
                           (plist-put pl :high temp)
                         (plist-put pl :low temp)))
              (unless (plist-get pl :high)
                (setq pl (plist-put pl :high temp)))
              (unless (plist-get pl :low)
                (setq pl (plist-put pl :low temp))))
            (setq pl (plist-put pl :pop (max (or (plist-get pl :pop) 0) pop)))
            (when (and daytime short)
              (setq pl (plist-put pl :short short))
              (setq pl (plist-put pl :day-name name)))
            (unless (plist-get pl :short)
              (setq pl (plist-put pl :short short)))
            (when (and daytime wind)
              (setq pl (plist-put pl :wind wind))
              (setq pl (plist-put pl :wind-dir wdir)))
            (unless (plist-get pl :wind)
              (setq pl (plist-put pl :wind wind))
              (setq pl (plist-put pl :wind-dir wdir)))
            (when (and daytime detail)
              (setq pl (plist-put pl :detail detail)))
            (unless (plist-get pl :detail)
              (setq pl (plist-put pl :detail detail)))
            (puthash date pl by-date)))))
    (mapcar
     (lambda (date)
       (let* ((pl (gethash date by-date))
              (y (nth 0 date)) (m (nth 1 date)) (d (nth 2 date))
              (time (encode-time 0 0 12 d m y))
              (label (format-time-string "%a %-d" time))
              (short (plist-get pl :short)))
         (list :date date
               :time time
               :label label
               :dow (format-time-string "%a" time)
               :dom (format-time-string "%-d" time)
               :high (plist-get pl :high)
               :low (plist-get pl :low)
               :pop (plist-get pl :pop)
               :wind (plist-get pl :wind)
               :wind-dir (plist-get pl :wind-dir)
               :short short
               :detail (plist-get pl :detail)
               :glyph (my/wx--condition-glyph short)
               :is-today (equal date today))))
     ;; NWS returns ~7 day+night pairs; cap the strip at a week.
     (seq-take (nreverse order) 7))))

(defun my/wx--hourly-for-date (date hourly-periods)
  "Filter HOURLY-PERIODS to those whose local date matches DATE (Y M D).
Return list of plists: :time :hour :temp :humidity :dewpoint :pop
:wind :wind-dir :short."
  (let (out)
    (dolist (p hourly-periods)
      (let ((start (my/wx--period-start p)))
        (when (and start (equal (my/wx--local-date start) date))
          (push
           (list :time start
                 :hour (my/wx--hour start)
                 :temp (my/wx--num (or (my/wx--json-get p 'temperature)
                                       (my/wx--json-get p "temperature")))
                 :humidity (my/wx--qty-value
                            (or (my/wx--json-get p 'relativeHumidity)
                                (my/wx--json-get p "relativeHumidity")))
                 :dewpoint (my/wx--qty-value
                            (or (my/wx--json-get p 'dewpoint)
                                (my/wx--json-get p "dewpoint")))
                 :pop (or (my/wx--qty-value
                           (or (my/wx--json-get p 'probabilityOfPrecipitation)
                               (my/wx--json-get p "probabilityOfPrecipitation")))
                          0)
                 :wind (or (my/wx--json-get p 'windSpeed)
                           (my/wx--json-get p "windSpeed"))
                 :wind-dir (or (my/wx--json-get p 'windDirection)
                               (my/wx--json-get p "windDirection"))
                 :short (or (my/wx--json-get p 'shortForecast)
                            (my/wx--json-get p "shortForecast")))
           out))))
    (nreverse out)))

(defun my/wx--enrich-hourly (hours)
  "Attach :qpf :snow :ice :wx-type from grid tables onto HOURS plists."
  (let* ((qpf-t (and my/wx--grid
                     (my/wx--expand-grid-values
                      (or (my/wx--json-get my/wx--grid 'quantitativePrecipitation)
                          (my/wx--json-get my/wx--grid "quantitativePrecipitation")))))
         (snow-t (and my/wx--grid
                      (my/wx--expand-grid-values
                       (or (my/wx--json-get my/wx--grid 'snowfallAmount)
                           (my/wx--json-get my/wx--grid "snowfallAmount")))))
         (ice-t (and my/wx--grid
                     (my/wx--expand-grid-values
                      (or (my/wx--json-get my/wx--grid 'iceAccumulation)
                          (my/wx--json-get my/wx--grid "iceAccumulation")))))
         (wx-t (and my/wx--grid
                    (my/wx--expand-grid-values
                     (or (my/wx--json-get my/wx--grid 'weather)
                         (my/wx--json-get my/wx--grid "weather"))))))
    (mapcar
     (lambda (h)
       (let* ((key (my/wx--hour-key (plist-get h :time)))
              (qpf (and qpf-t (my/wx--num (gethash key qpf-t))))
              (snow (and snow-t (my/wx--num (gethash key snow-t))))
              (ice (and ice-t (my/wx--num (gethash key ice-t))))
              (wtype (and wx-t (my/wx--weather-type-at wx-t (plist-get h :time)))))
         ;; Grid QPF is mm; convert for imperial display later at render.
         (setq h (plist-put h :qpf-mm qpf))
         (setq h (plist-put h :snow-mm snow))
         (setq h (plist-put h :ice-mm ice))
         (setq h (plist-put h :wx-type wtype))
         h))
     hours)))

(defun my/wx--precip-display (mm)
  "Format MM of liquid for the configured unit system."
  (when (and mm (> mm 0))
    (if (eq my/wx-units 'metric)
        (format "%.1fmm" mm)
      (format "%.2f\"" (my/wx--mm-to-in mm)))))

(defun my/wx--day-qpf-total-mm (date)
  "Sum quantitativePrecipitation for grid buckets that touch DATE.
Expanded hourly stamps repeat a bucket's total across every hour it
covers, so summing those would over-count — this reads the raw grid
series and counts each bucket at most once."
  (let* ((series (and my/wx--grid
                      (or (my/wx--json-get my/wx--grid 'quantitativePrecipitation)
                          (my/wx--json-get my/wx--grid "quantitativePrecipitation"))))
         (vals (and series (or (my/wx--json-get series 'values)
                               (my/wx--json-get series "values"))))
         (total 0.0))
    (dolist (entry (or vals ()))
      (let* ((vt (or (my/wx--json-get entry 'validTime)
                     (my/wx--json-get entry "validTime")))
             (raw (my/wx--num (or (my/wx--json-get entry 'value)
                                  (my/wx--json-get entry "value"))))
             (parts (and vt (split-string vt "/")))
             (start (and parts (my/wx--parse-iso (car parts))))
             (dur-h (if (and parts (cdr parts))
                        (max 1 (ceiling (or (my/wx--parse-iso-duration-hours (cadr parts)) 1)))
                      1))
             (touches nil))
        (when (and start raw)
          (dotimes (i dur-h)
            (when (equal (my/wx--local-date
                          (time-add start (seconds-to-time (* i 3600))))
                         date)
              (setq touches t)))
          (when touches (setq total (+ total raw))))))
    total))

(defun my/wx--summarize-precip-types (hours)
  "Human summary of precip types present across HOURS."
  (let (types)
    (dolist (h hours)
      (let ((wtype (plist-get h :wx-type))
            (short (plist-get h :short)))
        (when wtype (push wtype types))
        (when (and short (string-match-p "rain\\|snow\\|sleet\\|ice\\|shower\\|thunder" (downcase short)))
          (push short types))))
    (if (null types)
        "none expected"
      (mapconcat #'identity (seq-uniq (nreverse types)) " · "))))

;; ---------------------------------------------------------------------
;; Network
;; ---------------------------------------------------------------------

(defun my/wx--parse-json (string)
  (condition-case err
      (json-parse-string string :object-type 'alist :array-type 'list)
    (error
     (message "weather: JSON parse failed: %s" err)
     nil)))

(defun my/wx--curl (url callback)
  "GET URL with curl; CALLBACK receives the response body string or nil."
  (let ((buf (generate-new-buffer " *nws-curl*")))
    (make-process
     :name "nws-curl"
     :buffer buf
     :command (list "curl" "-sS" "--max-time" "20"
                    "-H" (format "User-Agent: %s" my/wx-user-agent)
                    "-H" "Accept: application/geo+json"
                    url)
     :connection-type 'pipe
     :sentinel
     (lambda (proc _event)
       (when (memq (process-status proc) '(exit signal))
         (let* ((exit (process-exit-status proc))
                (body (when (buffer-live-p buf)
                        (with-current-buffer buf
                          (buffer-string)))))
           (when (buffer-live-p buf) (kill-buffer buf))
           (funcall callback (and (eql exit 0) body))))))))

(defun my/wx--points-url ()
  (format "https://api.weather.gov/points/%.4f,%.4f"
          my/wx-latitude my/wx-longitude))

(defun my/wx-refresh (&optional force)
  "Fetch NWS forecast data. With FORCE, ignore in-flight coalescing."
  (interactive "P")
  (when (or force (not (string-prefix-p "loading" my/wx--status)))
    (cl-incf my/wx--fetch-token)
    (let ((token my/wx--fetch-token))
      (setq my/wx--status "loading…")
      (my/wx--render-if-visible)
      (my/wx--curl
       (my/wx--points-url)
       (lambda (body)
         (when (eql token my/wx--fetch-token)
           (let* ((json (and body (my/wx--parse-json body)))
                  (props (and json (or (my/wx--json-get json 'properties)
                                       (my/wx--json-get json "properties")))))
             (if (not props)
                 (progn
                   (setq my/wx--status "error: points lookup failed")
                   (run-at-time 0 nil #'my/wx--render-if-visible))
               (setq my/wx--points props)
               (let* ((city (my/wx--json-get props 'relativeLocation 'properties 'city))
                      (state (my/wx--json-get props 'relativeLocation 'properties 'state))
                      (forecast (my/wx--json-get props 'forecast))
                      (hourly (my/wx--json-get props 'forecastHourly))
                      (grid (my/wx--json-get props 'forecastGridData)))
                 (when (and city state)
                   (setq my/wx-location-name (format "%s, %s" city state)))
                 (setq my/wx--pending 3)
                 (dolist (spec (list (cons 'forecast forecast)
                                     (cons 'hourly hourly)
                                     (cons 'grid grid)))
                   (my/wx--curl
                    (cdr spec)
                    (lambda (b)
                      (my/wx--on-subfetch token (car spec) b)))))))))))))

(defun my/wx--on-subfetch (token kind body)
  "Handle one of the three parallel forecast fetches."
  (when (eql token my/wx--fetch-token)
    (let ((json (and body (my/wx--parse-json body))))
      (pcase kind
        ('forecast
         (setq my/wx--forecast-periods
               (or (my/wx--json-get json 'properties 'periods)
                   (my/wx--json-get json "properties" "periods"))))
        ('hourly
         (setq my/wx--hourly-periods
               (or (my/wx--json-get json 'properties 'periods)
                   (my/wx--json-get json "properties" "periods"))))
        ('grid
         (setq my/wx--grid
               (or (my/wx--json-get json 'properties)
                   (my/wx--json-get json "properties"))))))
    (setq my/wx--pending (max 0 (1- my/wx--pending)))
    (when (zerop my/wx--pending)
      (if (and my/wx--forecast-periods my/wx--hourly-periods)
          (progn
            (setq my/wx--days (my/wx--build-days my/wx--forecast-periods))
            (setq my/wx--selected
                  (or (cl-position-if (lambda (d) (plist-get d :is-today))
                                      my/wx--days)
                      0))
            (setq my/wx--updated-at (current-time))
            (setq my/wx--status "ready"))
        (setq my/wx--status "error: incomplete forecast payload"))
      ;; Defer UI rebuild — process filter / sentinel context.
      (run-at-time 0 nil #'my/wx--render-if-visible)
      (run-at-time 0 nil #'my/wx--maybe-refresh-dashboard))))

(defun my/wx--render-if-visible ()
  (when (get-buffer my/wx-buffer-name)
    (my/wx-open)))

(defun my/wx--maybe-refresh-dashboard ()
  "Rebuild the dashboard only if it's currently on screen, so the
footer summary picks up the new forecast without thrashing a hidden
buffer on every background poll."
  (when (and (fboundp 'my/dash-open)
             (boundp 'my/dash-buffer-name)
             (get-buffer-window my/dash-buffer-name))
    (my/dash-open)))

(defun my/wx-summary-string ()
  "Dashboard weather chip: just the temperature (no location, PoP, etc.).
Prefers the current hourly temp; falls back to today's high."
  (cond
   ((and my/wx--days (string= my/wx--status "ready"))
    (let* ((today (or (seq-find (lambda (d) (plist-get d :is-today)) my/wx--days)
                      (car my/wx--days)))
           (cur (when my/wx--hourly-periods
                  (let ((p (car my/wx--hourly-periods)))
                    (my/wx--num (or (my/wx--json-get p 'temperature)
                                    (my/wx--json-get p "temperature"))))))
           (temp (or cur (plist-get today :high))))
      (if temp (format "%.0f°" temp) "—")))
   ((string-prefix-p "error" my/wx--status) "—")
   (t "…")))

;; ---------------------------------------------------------------------
;; Layout dimensions
;; ---------------------------------------------------------------------

(defun my/wx--compute-dimensions ()
  (let* ((body (max 48 (window-body-width)))
         ;; Fixed left gutter (no center-align): variable-width icons
         ;; were making each strip row a different display width, so
         ;; :align-to centering shifted borders row-by-row ("pop out").
         (gutter 2)
         (available (max 48 (- body gutter 2)))
         (gap 1)
         (card (max 12 (min 14 (/ (- available (* 6 gap)) 7)))))
    (setq my/wx--day-card-width card)
    ;; Exact strip width: 7 cards + 6 single-column gaps.
    (setq my/wx--width (+ (* 7 card) (* 6 gap)))))

(defun my/wx--apply-alignment (start end)
  "Pin content to a fixed left gutter. Centering is intentionally
avoided here: nerd-icons and multi-width glyphs make per-line widths
differ, and center-align then makes box borders zigzag."
  (let ((prefix (propertize " " 'display '(space :align-to 2))))
    (put-text-property start end 'line-prefix prefix)
    (put-text-property start end 'wrap-prefix prefix)))

;; ---------------------------------------------------------------------
;; Rendering
;; ---------------------------------------------------------------------

(defun my/wx--insert (s)
  (insert s "\n"))

(defun my/wx--select-day (idx)
  (when (and my/wx--days (>= idx 0) (< idx (length my/wx--days)))
    (setq my/wx--selected idx)
    (my/wx-open)))

(defun my/wx--day-clickable (str idx)
  (propertize str
              'follow-link t
              'pointer 'hand
              'help-echo "Select this day"
              'keymap (let ((map (make-sparse-keymap)))
                        (define-key map [mouse-1]
                          (lambda () (interactive) (my/wx--select-day idx)))
                        (define-key map (kbd "RET")
                          (lambda () (interactive) (my/wx--select-day idx)))
                        map)))

(defconst my/wx--icon-cols 2
  "Column budget for a nerd-icon inside a day card.
Icons report string-width 1 but paint closer to 2 columns; we always
reserve this many columns and pixel-pad the glyph to fit exactly.")

(defun my/wx--plain-pad (s width)
  "Center plain string S in WIDTH columns using only ordinary spaces.
Uses `string-width' exclusively — safe for box-drawing alignment.
Truncates if S is too wide.

Important: do NOT pass a padding char to `truncate-string-to-width'
before centering — that right-pads to WIDTH first, so the subsequent
centering sees zero free columns and everything looks left-aligned."
  (let* ((s (or s ""))
         (s (if (> (string-width s) width)
                (truncate-string-to-width s width nil nil t)
              s))
         (sw (string-width s))
         (pad (max 0 (- width sw)))
         (left (/ pad 2))
         (right (- pad left)))
    (concat (make-string left ?\s) s (make-string right ?\s))))

(defun my/wx--nerd-icon-slot (icon &optional cols)
  "Pack ICON into exactly COLS columns (default `my/wx--icon-cols').

Buffer layout:
  [icon char][one pad char]   → string-width = 2

Visual layout:
  icon pixels + (space :width PIXEL-PAD) = COLS × frame-char-width

So box-drawing math (string-width) and on-screen paint agree — the
thing that kept shifting borders when we trusted string-width alone
or added a literal extra space next to the glyph."
  (let* ((cols (or cols my/wx--icon-cols))
         (icon (or icon "·"))
         (cw (max 1 (frame-char-width)))
         (want-px (* cols cw))
         (have-px (condition-case nil
                       (max 1 (string-pixel-width icon))
                     (error cw)))
         ;; If the glyph is wider than the slot, still emit a 0-px pad
         ;; so string-width stays at 2; slight clip beats a shifted strip.
         (pad-px (max 0 (- want-px have-px)))
         (pad (propertize " " 'display `(space :width (,pad-px)))))
    ;; Two buffer characters → string-width 2 (icon reports 1, space is 1).
    (concat icon pad)))

(defun my/wx--card-icon-cell (short inner)
  "Nerd-icon (or width-1 fallback) centered in INNER columns.
Always returns a string whose string-width is exactly INNER."
  (let* ((kind (my/wx--condition-kind short))
         (face (my/wx--icon-face kind))
         (nerd (when (fboundp 'nerd-icons-mdicon)
                 (ignore-errors
                   (nerd-icons-mdicon (my/wx--nerd-icon-name kind)
                                      :face face
                                      :height 1.0))))
         (slot-cols (min my/wx--icon-cols inner))
         (slot (if nerd
                   (my/wx--nerd-icon-slot nerd slot-cols)
                 ;; ASCII fallback: true width-1, pad with plain spaces.
                 (my/wx--plain-pad
                  (propertize (my/wx--condition-glyph short) 'face face)
                  slot-cols)))
         (slot-w (string-width slot))
         (pad (max 0 (- inner slot-w)))
         (left (/ pad 2))
         (right (- pad left)))
    (concat (make-string left ?\s) slot (make-string right ?\s))))

(defun my/wx--section-rule (title)
  "Section header with a rule that stops at the content width."
  (let* ((prefix (concat title " "))
         (pw (string-width prefix))
         (dashes (max 3 (- my/wx--width pw))))
    (concat (propertize prefix 'face 'my/wx-section)
            (propertize (make-string dashes ?─) 'face 'my/wx-rule))))

(defun my/wx--hour-axis-spaced (hours panel-width)
  "Hour labels under a spaced bar panel (bar space bar space …)."
  (let* ((n (length hours))
         (width (max panel-width (if (zerop n) 0 (1- (* n 2)))))
         (marks (make-vector width ?\s)))
    (when (> n 0)
      (dotimes (i n)
        (let ((h (nth i hours)))
          (when (and h (or (memq h '(0 6 12 18))
                           (and (= i (1- n)) (>= h 21))))
            (let* ((pos (* i 2))
                   (lab (format "%02d" h))
                   (pos (min pos (max 0 (- width (length lab))))))
              (dotimes (k (length lab))
                (aset marks (+ pos k) (aref lab k))))))))
    (propertize (apply #'string (append marks nil)) 'face 'my/wx-muted)))

(defun my/wx--insert-bar-metric (title values face hours &optional zero-is-blank fixed-lo fixed-hi annot)
  "Insert one metric block: title · range on one line, then bars + axis.
Annotation sits next to the title (not flung to the far right edge)."
  (let* ((panel (my/wx--bar-panel values face zero-is-blank fixed-lo fixed-hi))
         (rows (plist-get panel :rows))
         (pw (plist-get panel :width))
         (head (concat (propertize title 'face 'my/wx-section)
                       (if (and annot (not (string-empty-p annot)))
                           (concat (propertize "  ·  " 'face 'my/wx-muted)
                                   (propertize annot 'face 'my/wx-muted))
                         ""))))
    (my/wx--insert head)
    (insert "\n")
    (dolist (row rows)
      (my/wx--insert (concat "  " row)))
    (my/wx--insert (concat "  " (my/wx--hour-axis-spaced hours pw)))
    (insert "\n")))

(defun my/wx--insert-header ()
  (let* ((title (propertize my/wx-location-name 'face 'my/wx-header))
         (updated (if my/wx--updated-at
                      (format-time-string "%-I:%M %p" my/wx--updated-at)
                    "—"))
         (office (or (my/wx--json-get my/wx--points 'cwa)
                     (my/wx--json-get my/wx--points "cwa")))
         (meta (propertize
                (string-join
                 (delq nil
                       (list (and office (format "NWS %s" office))
                             (format "updated %s" updated)))
                 "  ·  ")
                'face 'my/wx-muted)))
    (my/wx--insert title)
    (my/wx--insert meta)
    (insert "\n")))

(defun my/wx--card-text-row (text inner border-face &optional face)
  "Plain-text card row. Total string-width is always INNER+2."
  (let* ((raw (if face (propertize (or text "") 'face face) (or text "")))
         (body (my/wx--plain-pad raw inner)))
    (concat (propertize "│" 'face border-face)
            body
            (propertize "│" 'face border-face))))

(defun my/wx--card-icon-row (short inner border-face)
  "Nerd-icon row: pixel-padded 2-col slot, centered in INNER.
string-width of the body is exactly INNER so │ borders stack."
  (let ((body (my/wx--card-icon-cell short inner)))
    (concat (propertize "│" 'face border-face)
            body
            (propertize "│" 'face border-face))))

(defun my/wx--day-card-lines (day idx width selected)
  "Scannable day card with nerd-icons that do not shift the box.

Icon and label stay on separate rows. The icon sits in a fixed
2-column pixel-padded slot (`my/wx--nerd-icon-slot') so string-width
math and on-screen paint agree."
  (let* ((border-face (if selected 'my/wx-day-selected 'my/wx-card-border))
         (inner (max 4 (- width 2)))
         (top (propertize (concat "╭" (make-string inner ?─) "╮") 'face border-face))
         (bot (propertize (concat "╰" (make-string inner ?─) "╯") 'face border-face))
         (short (plist-get day :short))
         (hi (plist-get day :high))
         (lo (plist-get day :low))
         (pop (plist-get day :pop))
         (name-face (if selected 'my/wx-day-selected 'my/wx-day-name))
         (name (format "%s %s%s"
                       (plist-get day :dow)
                       (plist-get day :dom)
                       (if (plist-get day :is-today) " ·" "")))
         (hi-s (if hi (format "%d°" (round hi)) "—"))
         (lo-s (if lo (format "%d°" (round lo)) "—"))
         (cond (my/wx--short-cond short))
         (pop-s (cond
                 ((null pop) "")
                 ((< pop 15) "—")
                 (t (format "%d%%" (round pop)))))
         (pop-face (if (and pop (>= pop 40)) 'my/wx-pop-warn 'my/wx-muted))
         (help (format "%s\nHigh %s  Low %s  PoP %s%%"
                       (or short "—")
                       (or hi-s "—") (or lo-s "—")
                       (if pop (format "%.0f" pop) "0")))
         (icon-row (my/wx--card-icon-row short inner border-face))
         (rows (list top
                     (my/wx--card-text-row name inner border-face name-face)
                     icon-row
                     (my/wx--card-text-row hi-s inner border-face 'my/wx-temp-high)
                     (my/wx--card-text-row lo-s inner border-face 'my/wx-temp-low)
                     (my/wx--card-text-row cond inner border-face 'my/wx-muted)
                     (my/wx--card-text-row pop-s inner border-face pop-face)
                     bot)))
    ;; Sanity: every row same string-width as the box top/bottom.
    (mapcar
     (lambda (line)
       (propertize (my/wx--day-clickable line idx) 'help-echo help))
     rows)))

(defun my/wx--insert-week-strip ()
  (if (null my/wx--days)
      (my/wx--insert (propertize "No forecast yet — press r to fetch." 'face 'my/wx-muted))
    (let* ((n (min 7 (length my/wx--days)))
           (width my/wx--day-card-width)
           (cards (cl-loop for i from 0 below n
                           collect (my/wx--day-card-lines
                                    (nth i my/wx--days) i width
                                    (= i my/wx--selected))))
           (nrows (length (car cards)))
           (gap " "))
      (dotimes (r nrows)
        (let ((line ""))
          (dotimes (c n)
            (setq line (concat line (nth r (nth c cards))))
            (when (< c (1- n)) (setq line (concat line gap))))
          (my/wx--insert line)))
      (insert "\n"))))

(defun my/wx--metric-chip (label value &optional face)
  (concat (propertize (format "%s " label) 'face 'my/wx-muted)
          (propertize (or value "—") 'face (or face 'my/wx-metric))))

(defun my/wx--insert-day-summary (day hours)
  "Hero block for the selected day: date, condition, metric chips.
Official NWS discussion is shown by default (`my/wx--show-detail');
toggle with d."
  (let* ((short (or (plist-get day :short) "—"))
         (hi (plist-get day :high))
         (lo (plist-get day :low))
         (pop (plist-get day :pop))
         (wind (my/wx--display-wind-mph-string (plist-get day :wind)))
         (wdir (plist-get day :wind-dir))
         (arrow (my/wx--wind-arrow wdir))
         (date-s (format-time-string "%A, %b %-d" (plist-get day :time)))
         (temp-hero (format "%s / %s"
                            (if hi (format "%d°" (round hi)) "—")
                            (if lo (format "%d°" (round lo)) "—")))
         (hum (let ((vs (delq nil (mapcar (lambda (h) (plist-get h :humidity)) hours))))
                (when vs
                  (format "%d–%d%%" (round (apply #'min vs)) (round (apply #'max vs))))))
         (chips (string-join
                 (delq nil
                       (list (my/wx--metric-chip "High/Low" temp-hero 'my/wx-temp-high)
                             (my/wx--metric-chip "Wind"
                                                 (format "%s %s" arrow wind))
                             (my/wx--metric-chip "PoP"
                                                 (format "%.0f%%" (or pop 0))
                                                 (if (and pop (>= pop 40))
                                                     'my/wx-pop-warn 'my/wx-metric))
                             (and hum (my/wx--metric-chip "Humidity" hum))))
                 (propertize "   " 'face 'my/wx-muted))))
    (my/wx--insert (propertize date-s 'face 'my/wx-section))
    (my/wx--insert
     (concat (my/wx--condition-icon short 1.0)
             "  "
             (propertize short 'face 'my/wx-hero)))
    (my/wx--insert chips)
    (if (and my/wx--show-detail (plist-get day :detail))
        (progn
          (insert "\n")
          (my/wx--insert (propertize "Official discussion" 'face 'my/wx-section))
          (let* ((detail (plist-get day :detail))
                 (wrap (max 24 (min 72 my/wx--width)))
                 (filled (my/wx--wrap-text detail wrap)))
            (dolist (ln (split-string filled "\n" t))
              (my/wx--insert (propertize ln 'face 'my/wx-muted))))
          (my/wx--insert
           (propertize "d  hide discussion" 'face 'my/wx-muted)))
      (my/wx--insert
       (propertize "d  show official discussion" 'face 'my/wx-muted)))
    (insert "\n")))

(defun my/wx--wrap-text (text width)
  "Fill TEXT to WIDTH columns without orphaning short trailing lines
when possible."
  (with-temp-buffer
    (let ((fill-column (max 20 width))
          (sentence-end-double-space nil))
      (insert (or text ""))
      (fill-region (point-min) (point-max)))
    (string-trim-right (buffer-string))))

(defun my/wx--insert-series-block (day hours)
  "Airy multi-row hourly bar panels with breathing room between metrics.
Each hour is its own column (bar + gap), three rows tall."
  (let* ((date (plist-get day :date))
         (temps (mapcar (lambda (h)
                          (let ((tmp (plist-get h :temp)))
                            (and tmp (my/wx--display-temp tmp))))
                        hours))
         (hums (mapcar (lambda (h) (plist-get h :humidity)) hours))
         (winds (mapcar (lambda (h)
                          (car (my/wx--wind-nums (plist-get h :wind))))
                        hours))
         (dirs (mapcar (lambda (h) (plist-get h :wind-dir)) hours))
         (pops (mapcar (lambda (h) (plist-get h :pop)) hours))
         (qpfs (mapcar (lambda (h)
                         (let ((mm (plist-get h :qpf-mm)))
                           (when mm
                             (if (eq my/wx-units 'metric) mm
                               (my/wx--mm-to-in mm)))))
                       hours))
         (snows (mapcar (lambda (h)
                          (let ((mm (plist-get h :snow-mm)))
                            (when mm
                              (if (eq my/wx-units 'metric) mm
                                (my/wx--mm-to-in mm)))))
                        hours))
         (ices (mapcar (lambda (h)
                         (let ((mm (plist-get h :ice-mm)))
                           (when mm
                             (if (eq my/wx-units 'metric) mm
                               (my/wx--mm-to-in mm)))))
                       hours))
         (hrs (mapcar (lambda (h) (plist-get h :hour)) hours))
         (dom-dir (my/wx--dominant-wind-dir dirs))
         (dir-note (if dom-dir
                       (format "%s %s" (my/wx--wind-arrow dom-dir) dom-dir)
                     "")))
    (if (null hours)
        (my/wx--insert (propertize "  No hourly data for this day." 'face 'my/wx-muted))

      (my/wx--insert (my/wx--section-rule "Hourly"))
      (insert "\n")

      (let* ((nums (delq nil (copy-sequence temps)))
             (annot (when nums
                      (format "%.0f–%.0f%s"
                              (apply #'min nums) (apply #'max nums)
                              (my/wx--temp-unit)))))
        (my/wx--insert-bar-metric "Temperature" temps 'my/wx-series-temp
                                  hrs nil nil nil annot))

      (let* ((nums (delq nil (copy-sequence hums)))
             (annot (when nums
                      (format "%.0f–%.0f%%"
                              (apply #'min nums) (apply #'max nums)))))
        (my/wx--insert-bar-metric "Humidity" hums 'my/wx-series-humidity
                                  hrs nil 0 100 annot))

      (let* ((nums (delq nil (copy-sequence winds)))
             (annot (when nums
                      (format "%.0f–%.0f %s %s"
                              (apply #'min nums) (apply #'max nums)
                              (my/wx--wind-unit) dir-note))))
        (my/wx--insert-bar-metric "Wind" winds 'my/wx-series-wind
                                  hrs nil nil nil annot))

      (let* ((nums (delq nil (copy-sequence pops)))
             (annot (when nums (format "max %.0f%%" (apply #'max nums)))))
        (my/wx--insert-bar-metric "PoP" pops 'my/wx-series-precip
                                  hrs nil 0 100 annot))

      (when (seq-some (lambda (x) (and x (> x 0))) qpfs)
        (let* ((day-qpf (and date (my/wx--day-qpf-total-mm date)))
               (annot (if (and day-qpf (> day-qpf 0))
                          (format "Σ %s" (my/wx--precip-display day-qpf))
                        "")))
          (my/wx--insert-bar-metric "Rain" qpfs 'my/wx-series-precip
                                    hrs t nil nil annot)))

      (when (seq-some (lambda (x) (and x (> x 0))) snows)
        (my/wx--insert-bar-metric "Snow" snows 'my/wx-series-snow
                                  hrs t nil nil nil))
      (when (seq-some (lambda (x) (and x (> x 0))) ices)
        (my/wx--insert-bar-metric "Ice" ices 'my/wx-series-ice
                                  hrs t nil nil nil))

      (my/wx--insert (my/wx--section-rule "Precipitation"))
      (insert "\n")
      (my/wx--insert (concat "  " (my/wx--precip-narrative hours date)))
      (insert "\n"))))

(defun my/wx--insert-help ()
  (my/wx--insert
   (propertize
    "h/l days   1–7 jump   d discussion   r refresh   u units   q quit"
    'face 'my/wx-muted)))

(defun my/wx--insert-loading ()
  (my/wx--insert (propertize "  Fetching forecast from api.weather.gov…"
                             'face 'my/wx-muted))
  (my/wx--insert (propertize (format "  %s (%.4f, %.4f)"
                                     my/wx-location-name
                                     my/wx-latitude my/wx-longitude)
                             'face 'my/wx-muted)))

(defun my/wx-open ()
  "Open or rebuild the weather buffer."
  (interactive)
  (let ((buf (get-buffer-create my/wx-buffer-name))
        (win (or (get-buffer-window my/wx-buffer-name) (selected-window))))
    (with-selected-window win
      (with-current-buffer buf
        (let ((inhibit-read-only t)
              (sel my/wx--selected))
          (my/wx--compute-dimensions)
          (erase-buffer)
          (my/wx--insert-header)
          (cond
           ((and my/wx--days (string= my/wx--status "ready"))
            (my/wx--insert-week-strip)
            (let* ((day (nth (max 0 (min sel (1- (length my/wx--days))))
                             my/wx--days))
                   (hours (my/wx--enrich-hourly
                           (my/wx--hourly-for-date
                            (plist-get day :date) my/wx--hourly-periods))))
              (my/wx--insert-day-summary day hours)
              (my/wx--insert-series-block day hours)))
           ((string-prefix-p "error" my/wx--status)
            (my/wx--insert (propertize (concat "  " my/wx--status) 'face 'error))
            (my/wx--insert (propertize "  Press r to retry." 'face 'my/wx-muted)))
           (t (my/wx--insert-loading)))
          (my/wx--insert-help)
          (my/wx--apply-alignment (point-min) (point-max))
          (my/wx-mode)
          (goto-char (point-min))))
      (switch-to-buffer buf)))
  ;; Kick a fetch if we have nothing yet
  (when (and (not (string= my/wx--status "ready"))
             (not (string-prefix-p "loading" my/wx--status)))
    (my/wx-refresh)))

;; ---------------------------------------------------------------------
;; Commands
;; ---------------------------------------------------------------------

(defun my/wx-next-day ()
  (interactive)
  (my/wx--select-day (min (1- (length my/wx--days)) (1+ my/wx--selected))))

(defun my/wx-prev-day ()
  (interactive)
  (my/wx--select-day (max 0 (1- my/wx--selected))))

(defun my/wx-goto-day-n (n)
  "Jump to day N (1-based) in the week strip."
  (interactive "nDay (1-7): ")
  (my/wx--select-day (1- (max 1 (min 7 n)))))

(defun my/wx-toggle-units ()
  (interactive)
  (setq my/wx-units (if (eq my/wx-units 'imperial) 'metric 'imperial))
  (my/wx-open)
  (message "Weather units: %s" my/wx-units))

(defun my/wx-toggle-detail ()
  "Toggle the official NWS discussion paragraph under the day hero."
  (interactive)
  (setq my/wx--show-detail (not my/wx--show-detail))
  (my/wx-open))

(define-derived-mode my/wx-mode special-mode "Weather"
  "Major mode for the custom weekly weather view."
  (setq buffer-read-only t
        truncate-lines t
        cursor-type nil)
  (display-line-numbers-mode -1)
  (evil-define-key '(normal motion) my/wx-mode-map
    (kbd "l") #'my/wx-next-day
    (kbd "h") #'my/wx-prev-day
    (kbd "j") #'my/wx-next-day
    (kbd "k") #'my/wx-prev-day
    (kbd "w") #'my/wx-next-day
    (kbd "b") #'my/wx-prev-day
    (kbd "r") #'my/wx-refresh
    (kbd "g") #'my/wx-refresh
    (kbd "u") #'my/wx-toggle-units
    (kbd "d") #'my/wx-toggle-detail
    (kbd "1") (lambda () (interactive) (my/wx-goto-day-n 1))
    (kbd "2") (lambda () (interactive) (my/wx-goto-day-n 2))
    (kbd "3") (lambda () (interactive) (my/wx-goto-day-n 3))
    (kbd "4") (lambda () (interactive) (my/wx-goto-day-n 4))
    (kbd "5") (lambda () (interactive) (my/wx-goto-day-n 5))
    (kbd "6") (lambda () (interactive) (my/wx-goto-day-n 6))
    (kbd "7") (lambda () (interactive) (my/wx-goto-day-n 7))
    (kbd "q") #'quit-window))

(evil-define-key 'normal 'global (kbd "<leader>o w") #'my/wx-open)

(with-eval-after-load 'which-key
  (which-key-add-key-based-replacements "SPC o w" "weather"))

;; Background refresh
(unless my/wx--refresh-timer
  (setq my/wx--refresh-timer
        (run-at-time 2 my/wx-refresh-seconds #'my/wx-refresh)))

;; Prime data early so the dashboard summary is ready soon after startup.
(run-at-time 1.5 nil #'my/wx-refresh)

(provide 'init-weather)
;;; init-weather.el ends here
