;;; init-radar.el --- Native NWS warning / storm-signature map -*- lexical-binding: t; -*-

;;; Commentary:
;; Radar desk — ambitious native render, no Ridge GIF embeds.
;;
;; Graphical map (Emacs `svg.el`):
;;   · Vector basemap from free GeoJSON in radar-geo/
;;     (US states / NY counties / Long Island+NYC boroughs)
;;   · Thin terracotta-tinted borders, filled land, dark water
;;   · NWS alert polygons shaded by severity (translucent fills)
;;   · Base reflectivity heat: IEM NEXRAD N0Q WMS is *sampled*
;;     then recolored with an Anthropic-friendly ramp and painted
;;     as our own SVG rects (data, not their image chrome)
;;
;; Text panels below: storm radar signatures + warning list.
;; Modes: CONUS (1) · New York (2) · Long Island (3).
;; TTY/batch falls back to the character-grid basemap.
;;
;; Process filters never rebuild the buffer directly.

;;; Code:

(require 'cl-lib)
(require 'seq)
(require 'json)
(require 'parse-time)
(require 'svg)
(require 'dom)

;; ---------------------------------------------------------------------
;; Config
;; ---------------------------------------------------------------------

(defconst my/radar-buffer-name "*radar*")

(defcustom my/radar-user-agent
  (if (boundp 'my/wx-user-agent)
      my/wx-user-agent
    "emacs-dsch-config (personal radar; contact: local)")
  "User-Agent for api.weather.gov."
  :type 'string :group 'my-weather)

(defcustom my/radar-refresh-seconds 120
  "How often to re-fetch active alerts (seconds)."
  :type 'integer :group 'my-weather)

(defcustom my/radar-map-width 78
  "Character width of the native vector map grid."
  :type 'integer :group 'my-weather)

(defcustom my/radar-map-height 28
  "Fallback map height; live height is aspect-corrected per region."
  :type 'integer :group 'my-weather)

(defconst my/radar-geo-dir
  (expand-file-name "radar-geo" user-emacs-directory)
  "Directory of cached boundary GeoJSON (US states, NY counties, LI).")

(defconst my/radar-geo-sources
  '((us-states
     . "https://raw.githubusercontent.com/PublicaMundi/MappingAPI/master/data/geojson/us-states.json")
    (us-counties
     . "https://raw.githubusercontent.com/plotly/datasets/master/geojson-counties-fips.json"))
  "Network fallbacks if local radar-geo/ files are missing.")

(defconst my/radar-modes
  '((conus
     :label "CONUS"
     :title "Continental US"
     :lat-min 24.5 :lat-max 49.5
     :lon-min -125.0 :lon-max -66.5
     :geo us-states
     :border-all t
     :markers (("SEA" 47.6 -122.3) ("DEN" 39.7 -105.0)
               ("CHI" 41.9 -87.6) ("NYC" 40.7 -74.0)
               ("ATL" 33.7 -84.4) ("DAL" 32.8 -96.8)
               ("LAX" 34.0 -118.2) ("MIA" 25.8 -80.2)))
    (new-york
     :label "New York"
     :title "New York State"
     :lat-min 40.45 :lat-max 45.05
     :lon-min -79.85 :lon-max -71.75
     :geo ny-counties
     :border-all t
     :markers (("BUF" 42.9 -78.9) ("ROC" 43.2 -77.6)
               ("SYR" 43.0 -76.1) ("ALB" 42.7 -73.8)
               ("NYC" 40.7 -74.0) ("ITH" 42.4 -76.5)))
    (long-island
     :label "Long Island"
     :title "Long Island + NYC"
     :lat-min 40.48 :lat-max 41.25
     :lon-min -74.15 :lon-max -71.80
     :geo long-island
     :border-all t
     :markers (("NYC" 40.71 -74.01) ("JFK" 40.64 -73.78)
               ("ISP" 40.80 -73.10) ("STB" 40.93 -73.14)
               ("MTP" 41.00 -72.30) ("ORK" 40.96 -72.18))))
  "Region definitions: bounding box, basemap layer, city markers.")

;; Long Island / NYC zone prefixes used when an alert has no geometry.
(defconst my/radar-li-zone-re
  (concat "\\`\\(NYZ07[89]\\|NYZ08[0-9]\\|NYZ17[6-9]\\|NYZ178\\|"
          "NYC0\\|"
          "ANZ33[5-8]\\|ANZ35[0-5]\\)")
  "UGC regex for Long Island, NYC, and adjacent marine zones.")

(defconst my/radar-ny-zone-re "\\`\\(NY[CZ]\\|ANZ3\\)"
  "UGC regex for New York state land + nearby marine.")

;; ---------------------------------------------------------------------
;; State
;; ---------------------------------------------------------------------

(defvar my/radar--mode 'long-island
  "Current focus mode: conus | new-york | long-island.")
(defvar my/radar--alerts nil
  "Parsed list of alert plists from the last successful fetch.")
(defvar my/radar--status "idle")
(defvar my/radar--updated-at nil)
(defvar my/radar--fetch-token 0)
(defvar my/radar--selected 0
  "Index into the visible alert list for the detail pane.")
(defvar my/radar--refresh-timer nil)
(defvar my/radar--show-advisories nil
  "When non-nil, include Minor/Unknown severity (noisier).")
(defvar my/radar--width 80)
(defvar my/radar--geo-cache (make-hash-table :test 'eq)
  "Loaded GeoJSON FeatureCollections keyed by :geo symbol.")
(defvar my/radar--show-radar t
  "When non-nil, sample and paint base reflectivity under the basemap.")
(defvar my/radar--refl-cache (make-hash-table :test 'eq)
  "Per-mode reflectivity grids: vector of row vectors, values 0.0–1.0 or nil.")
(defvar my/radar--refl-status "idle")
(defvar my/radar--svg-px-w 860
  "SVG canvas width in pixels.")
(defvar my/radar--use-svg t
  "Render the map as a colored SVG (the ambitious path).")
(defvar my/radar--show-detail nil
  "When non-nil, expand the selected alert's full NWS description.")
(defvar my/radar--list-limit 10
  "Max rows in the warnings list before \"+N more\".")
(defvar my/radar--sig-limit 6
  "Max rows in the storm-signatures strip.")

;; ---------------------------------------------------------------------
;; Faces
;; ---------------------------------------------------------------------

(defface my/radar-header
  '((t :inherit my/wx-header))
  "Radar buffer title.")
(defface my/radar-muted
  '((t :inherit my/wx-muted))
  "Secondary radar text.")
(defface my/radar-section
  '((t :inherit my/wx-section))
  "Section headers.")
(defface my/radar-map-frame
  '((t :inherit my/wx-card-border))
  "Map outer frame.")
(defface my/radar-map-water
  '((t :inherit shadow))
  "Water / out-of-region cells.")
(defface my/radar-map-land
  '((t :inherit default))
  "Land fill inside political polygons.")
(defface my/radar-map-border
  '((t :inherit link :weight bold))
  "Vector-stroked political borders.")
(defface my/radar-map-marker
  '((t :inherit my/wx-muted :weight bold))
  "City markers on the map.")
(defface my/radar-sev-extreme
  '((t :inherit error :weight bold))
  "Extreme severity.")
(defface my/radar-sev-severe
  '((t :inherit warning :weight bold))
  "Severe severity.")
(defface my/radar-sev-moderate
  '((t :inherit link :weight bold))
  "Moderate severity.")
(defface my/radar-sev-minor
  '((t :inherit shadow))
  "Minor severity.")
(defface my/radar-sig
  '((t :inherit font-lock-function-name-face))
  "Storm signature chips (hail, motion, radar-indicated).")
(defface my/radar-mode-on
  '((t :inherit my/wx-day-selected :weight bold))
  "Active mode pill.")
(defface my/radar-mode-off
  '((t :inherit my/wx-muted))
  "Inactive mode pill.")
(defface my/radar-selected
  '((t :inherit highlight))
  "Selected alert row.")

;; ---------------------------------------------------------------------
;; Helpers
;; ---------------------------------------------------------------------

(defun my/radar--mode-plist (&optional mode)
  (cdr (or (assq (or mode my/radar--mode) my/radar-modes)
           (assq 'conus my/radar-modes))))

(defun my/radar--json-get (obj &rest keys)
  (let ((cur obj))
    (dolist (k keys cur)
      (setq cur
            (cond
             ((null cur) nil)
             ((hash-table-p cur)
              (or (gethash k cur)
                  (gethash (symbol-name k) cur)
                  (and (stringp k) (gethash (intern-soft k) cur))))
             ((listp cur)
              (or (alist-get k cur nil nil #'equal)
                  (alist-get (if (symbolp k) (symbol-name k) (intern-soft k))
                             cur nil nil #'equal)))
             (t nil))))))

(defun my/radar--as-list (x)
  (cond ((null x) nil)
        ((listp x) x)
        (t (list x))))

(defun my/radar--parse-json (string)
  (condition-case err
      (json-parse-string string :object-type 'alist :array-type 'list)
    (error
     (message "radar: JSON parse failed: %s" err)
     nil)))

(defun my/radar--severity-rank (sev)
  (pcase (and sev (downcase sev))
    ("extreme" 4)
    ("severe" 3)
    ("moderate" 2)
    ("minor" 1)
    (_ 0)))

(defun my/radar--severity-face (sev)
  (pcase (and sev (downcase sev))
    ("extreme" 'my/radar-sev-extreme)
    ("severe" 'my/radar-sev-severe)
    ("moderate" 'my/radar-sev-moderate)
    (_ 'my/radar-sev-minor)))

(defun my/radar--event-glyph (event)
  "Single-column map glyph for EVENT name."
  (let ((e (downcase (or event ""))))
    (cond
     ((string-match-p "tornado" e) "T")
     ((string-match-p "severe thunderstorm" e) "S")
     ((string-match-p "flash flood" e) "F")
     ((string-match-p "flood" e) "f")
     ((string-match-p "winter\\|blizzard\\|ice storm" e) "*")
     ((string-match-p "heat" e) "H")
     ((string-match-p "fire\\|red flag" e) "R")
     ((string-match-p "wind" e) "W")
     ((string-match-p "marine\\|coastal\\|rip" e) "M")
     ((string-match-p "special weather" e) "s")
     ((string-match-p "watch" e) "o")
     ((string-match-p "warning" e) "!")
     (t "+"))))

(defun my/radar--section-rule (title width)
  (let* ((prefix (concat title " "))
         (dashes (max 3 (- width (string-width prefix)))))
    (concat (propertize prefix 'face 'my/radar-section)
            (propertize (make-string dashes ?─) 'face 'my/radar-map-frame))))

;; ---------------------------------------------------------------------
;; Geometry
;; ---------------------------------------------------------------------

(defun my/radar--ring-centroid (ring)
  "Average of RING ((lon lat) ...)."
  (let ((xs 0.0) (ys 0.0) (n 0))
    (dolist (pt ring)
      (when (and (consp pt) (numberp (car pt)) (numberp (cadr pt)))
        (setq xs (+ xs (car pt))
              ys (+ ys (cadr pt))
              n (1+ n))))
    (when (> n 0)
      (cons (/ xs n) (/ ys n)))))

(defun my/radar--geometry-centroid (geom)
  "Return (LON . LAT) centroid of a GeoJSON GEOM alist, or nil."
  (when geom
    (let* ((type (or (my/radar--json-get geom 'type)
                     (my/radar--json-get geom "type")))
           (coords (or (my/radar--json-get geom 'coordinates)
                       (my/radar--json-get geom "coordinates"))))
      (cond
       ((and (member type '("Point" point)) (consp coords))
        (cons (car coords) (cadr coords)))
       ((and (member type '("Polygon" polygon)) (consp coords))
        (my/radar--ring-centroid (car coords)))
       ((and (member type '("MultiPolygon" multipolygon)) (consp coords))
        (my/radar--ring-centroid (car (car coords))))
       (t nil)))))

(defun my/radar--in-box-p (lon lat mode-pl)
  (and (numberp lon) (numberp lat)
       (>= lat (plist-get mode-pl :lat-min))
       (<= lat (plist-get mode-pl :lat-max))
       (>= lon (plist-get mode-pl :lon-min))
       (<= lon (plist-get mode-pl :lon-max))))

(defun my/radar--ugc-list (props)
  (let* ((geocode (or (my/radar--json-get props 'geocode)
                      (my/radar--json-get props "geocode")))
         (ugc (or (my/radar--json-get geocode 'UGC)
                  (my/radar--json-get geocode "UGC"))))
    (my/radar--as-list ugc)))

(defun my/radar--alert-in-mode-p (alert mode)
  "Does ALERT belong in MODE's focus region?"
  (let* ((pl (my/radar--mode-plist mode))
         (lon (plist-get alert :lon))
         (lat (plist-get alert :lat))
         (area (downcase (or (plist-get alert :area) "")))
         (ugc (plist-get alert :ugc)))
    (pcase mode
      ('conus t)
      ('new-york
       (or (my/radar--in-box-p lon lat pl)
           (cl-some (lambda (u) (string-match-p my/radar-ny-zone-re u)) ugc)
           (string-match-p "new york\\|\\bny\\b" area)))
      ('long-island
       (or (my/radar--in-box-p lon lat pl)
           (cl-some (lambda (u) (string-match-p my/radar-li-zone-re u)) ugc)
           (string-match-p
            "long island\\|suffolk\\|nassau\\|queens\\|brooklyn\\|hampton\\|montauk\\|fire island\\|stony brook\\|islip"
            area)))
      (_ t))))

;; ---------------------------------------------------------------------
;; Parse alerts → plists
;; ---------------------------------------------------------------------

(defun my/radar--param-first (params key)
  "First string value for KEY in NWS parameters alist."
  (let* ((v (or (my/radar--json-get params key)
                (my/radar--json-get params (symbol-name key))))
         (v (car (my/radar--as-list v))))
    (and v (not (eq v :null)) (format "%s" v))))

(defun my/radar--parse-motion (raw)
  "Humanize eventMotionDescription like
\"2026-08-01T02:25:00-00:00...storm...275DEG...34KT...37.79,-90.81\"."
  (when (and raw (stringp raw))
    (let* ((parts (split-string raw "\\.\\.\\." t))
           (dir (cl-find-if (lambda (p) (string-match-p "DEG" p)) parts))
           (spd (cl-find-if (lambda (p) (string-match-p "KT" p)) parts))
           (deg (and dir (string-match "\\([0-9]+\\)" dir)
                     (string-to-number (match-string 1 dir))))
           (kt (and spd (string-match "\\([0-9]+\\)" spd)
                    (string-to-number (match-string 1 spd))))
           (compass (and deg
                         (aref ["N" "NNE" "NE" "ENE" "E" "ESE" "SE" "SSE"
                                "S" "SSW" "SW" "WSW" "W" "WNW" "NW" "NNW"]
                               (mod (round (/ (float deg) 22.5)) 16))))
           (mph (and kt (round (* kt 1.15078)))))
      (cond
       ((and compass mph) (format "%s at %d mph" compass mph))
       (compass (format "moving %s" compass))
       (t nil)))))

(defun my/radar--parse-alert-feature (feat)
  "Turn one GeoJSON feature into a flat plist."
  (let* ((props (or (my/radar--json-get feat 'properties)
                    (my/radar--json-get feat "properties")))
         (geom (or (my/radar--json-get feat 'geometry)
                   (my/radar--json-get feat "geometry")))
         (cen (my/radar--geometry-centroid geom))
         (params (or (my/radar--json-get props 'parameters)
                     (my/radar--json-get props "parameters")))
         (event (or (my/radar--json-get props 'event)
                    (my/radar--json-get props "event")
                    "Alert"))
         (sev (or (my/radar--json-get props 'severity)
                  (my/radar--json-get props "severity")))
         (hail (my/radar--param-first params 'maxHailSize))
         (tor (my/radar--param-first params 'tornadoDetection))
         (ff (my/radar--param-first params 'flashFloodDetection))
         (wind (my/radar--param-first params 'maxWindGust))
         (threat (my/radar--param-first params 'thunderstormDamageThreat))
         (motion-raw (my/radar--param-first params 'eventMotionDescription))
         (motion (my/radar--parse-motion motion-raw))
         (sigs (delq nil
                     (list
                      (and hail (not (member hail '("0.00" "0" "Up to 0")))
                           (format "hail %s\"" (replace-regexp-in-string
                                                "Up to " "≤" hail)))
                      (and wind (format "gust %s" wind))
                      (and tor (format "tornado %s"
                                       (downcase (replace-regexp-in-string
                                                  "_" " " tor))))
                      (and ff (format "flood %s"
                                      (downcase (replace-regexp-in-string
                                                 "_" " " ff))))
                      (and threat (format "threat %s"
                                          (downcase (replace-regexp-in-string
                                                     "_" " " threat))))
                      (and motion (format "motion %s" motion))))))
    (list :event event
          :severity sev
          :rank (my/radar--severity-rank sev)
          :urgency (or (my/radar--json-get props 'urgency)
                       (my/radar--json-get props "urgency"))
          :certainty (or (my/radar--json-get props 'certainty)
                         (my/radar--json-get props "certainty"))
          :headline (or (my/radar--json-get props 'headline)
                        (my/radar--json-get props "headline"))
          :area (or (my/radar--json-get props 'areaDesc)
                    (my/radar--json-get props "areaDesc")
                    "")
          :description (or (my/radar--json-get props 'description)
                           (my/radar--json-get props "description"))
          :instruction (or (my/radar--json-get props 'instruction)
                           (my/radar--json-get props "instruction"))
          :expires (or (my/radar--json-get props 'expires)
                       (my/radar--json-get props "expires"))
          :onset (or (my/radar--json-get props 'onset)
                     (my/radar--json-get props "onset"))
          :ugc (my/radar--ugc-list props)
          :lon (car cen)
          :lat (cdr cen)
          :rings (my/radar--simplify-rings (my/radar--geometry-rings geom) 48)
          :glyph (my/radar--event-glyph event)
          :signatures sigs
          :has-signature (and sigs t)
          :storm-p (or (and sigs t)
                       (let ((e (downcase event)))
                         (string-match-p
                          "tornado\\|severe thunderstorm\\|flash flood"
                          e))))))

(defun my/radar--simplify-rings (rings max-pts)
  "Thin each RING to about MAX-PTS vertices for SVG performance."
  (mapcar
   (lambda (ring)
     (let ((n (length ring)))
       (if (<= n max-pts) ring
         (let* ((stride (max 1 (/ n max-pts)))
                (out nil)
                (i 0))
           (while (< i (1- n))
             (push (nth i ring) out)
             (setq i (+ i stride)))
           (push (nth (1- n) ring) out)
           (setq out (nreverse out))
           (unless (equal (car out) (car (last out)))
             (setq out (append out (list (car out)))))
           out))))
   (or rings ())))

(defun my/radar--parse-collection (json)
  (let* ((features (or (my/radar--json-get json 'features)
                       (my/radar--json-get json "features")))
         (alerts (mapcar #'my/radar--parse-alert-feature (or features ()))))
    (setq alerts
          (sort alerts
                (lambda (a b)
                  (let ((ra (plist-get a :rank))
                        (rb (plist-get b :rank)))
                    (if (/= ra rb) (> ra rb)
                      (string-lessp (or (plist-get a :event) "")
                                    (or (plist-get b :event) "")))))))
    alerts))

(defun my/radar--visible-alerts ()
  "Alerts for the current mode, optionally dropping minor noise."
  (let ((mode my/radar--mode))
    (seq-filter
     (lambda (a)
       (and (my/radar--alert-in-mode-p a mode)
            (or my/radar--show-advisories
                (>= (plist-get a :rank) 2) ; moderate+
                (plist-get a :storm-p))))
     (or my/radar--alerts ()))))

;; ---------------------------------------------------------------------
;; Network
;; ---------------------------------------------------------------------

(defun my/radar--curl (url callback)
  (let ((buf (generate-new-buffer " *nws-radar*")))
    (make-process
     :name "nws-radar"
     :buffer buf
     :command (list "curl" "-sS" "--max-time" "25"
                    "-H" (format "User-Agent: %s" my/radar-user-agent)
                    "-H" "Accept: application/geo+json"
                    url)
     :connection-type 'pipe
     :sentinel
     (lambda (proc _event)
       (when (memq (process-status proc) '(exit signal))
         (let* ((exit (process-exit-status proc))
                (body (when (buffer-live-p buf)
                        (with-current-buffer buf (buffer-string)))))
           (when (buffer-live-p buf) (kill-buffer buf))
           (funcall callback (and (eql exit 0) body))))))))

(defun my/radar-refresh (&optional force)
  "Fetch active NWS alerts and rebuild the radar buffer."
  (interactive "P")
  (when (or force (not (string-prefix-p "loading" my/radar--status)))
    (cl-incf my/radar--fetch-token)
    (let ((token my/radar--fetch-token))
      (setq my/radar--status "loading…")
      (my/radar--render-if-visible)
      (my/radar--curl
       "https://api.weather.gov/alerts/active?status=actual&message_type=alert,update"
       (lambda (body)
         (when (eql token my/radar--fetch-token)
           (let ((json (and body (my/radar--parse-json body))))
             (if (not json)
                 (setq my/radar--status "error: fetch failed")
               (setq my/radar--alerts (my/radar--parse-collection json)
                     my/radar--updated-at (current-time)
                     my/radar--status "ready"
                     my/radar--selected 0))
             (run-at-time 0 nil #'my/radar--render-if-visible))))))))

(defun my/radar--render-if-visible ()
  (when (get-buffer my/radar-buffer-name)
    (my/radar-open)))

;; ---------------------------------------------------------------------
;; Vector basemap (GeoJSON → character grid)
;; ---------------------------------------------------------------------

(defun my/radar--geo-path (key)
  (expand-file-name
   (pcase key
     ('us-states "us-states.json")
     ('ny-counties "ny-counties.json")
     ('long-island "long-island.json")
     (_ (format "%s.json" key)))
   my/radar-geo-dir))

(defun my/radar--load-geo (key)
  "Load FeatureCollection KEY from radar-geo/, caching in memory.
Returns a list of features (alist), or nil."
  (or (gethash key my/radar--geo-cache)
      (let* ((path (my/radar--geo-path key))
             (json (when (file-readable-p path)
                     (with-temp-buffer
                       (insert-file-contents path)
                       (my/radar--parse-json (buffer-string)))))
             (features (and json
                            (or (my/radar--json-get json 'features)
                                (my/radar--json-get json "features")))))
        (when features
          (puthash key features my/radar--geo-cache)
          features))))

(defun my/radar--ensure-geo (mode-pl)
  "Ensure basemap for MODE-PL is loaded. Returns feature list or nil."
  (my/radar--load-geo (plist-get mode-pl :geo)))

(defun my/radar--map-size (mode-pl)
  "Return (COLS . ROWS) aspect-corrected for MODE-PL's bounding box.
Longitude degrees are scaled by cos(mid-lat) so shapes aren't squashed."
  (let* ((cols (max 48 (min 96 my/radar-map-width)))
         (lat0 (plist-get mode-pl :lat-min))
         (lat1 (plist-get mode-pl :lat-max))
         (lon0 (plist-get mode-pl :lon-min))
         (lon1 (plist-get mode-pl :lon-max))
         (mid-lat (/ (+ lat0 lat1) 2.0))
         (geo-w (* (- lon1 lon0) (max 0.2 (cos (* mid-lat (/ float-pi 180.0))))))
         (geo-h (- lat1 lat0))
         ;; Character cells are ~2× taller than wide in most fonts; compensate.
         (rows (max 14 (min 40 (round (* (/ geo-h geo-w) cols 0.55))))))
    (cons cols rows)))

(defun my/radar--project (lon lat mode-pl cols rows)
  "Project LON/LAT to floating grid coords (xf . yf), y growing downward."
  (let* ((lat0 (plist-get mode-pl :lat-min))
         (lat1 (plist-get mode-pl :lat-max))
         (lon0 (plist-get mode-pl :lon-min))
         (lon1 (plist-get mode-pl :lon-max))
         (fx (/ (- lon lon0) (max 1e-9 (- lon1 lon0))))
         (fy (/ (- lat lat0) (max 1e-9 (- lat1 lat0))))
         (x (* fx (1- cols)))
         (y (* (- 1.0 fy) (1- rows))))
    (cons x y)))

(defun my/radar--lonlat-to-cell (lon lat mode-pl cols rows)
  "Integer cell for LON/LAT, or nil if outside the view."
  (when (my/radar--in-box-p lon lat mode-pl)
    (let* ((p (my/radar--project lon lat mode-pl cols rows))
           (x (min (1- cols) (max 0 (floor (+ (car p) 0.5)))))
           (y (min (1- rows) (max 0 (floor (+ (cdr p) 0.5))))))
      (cons x y))))

(defun my/radar--bresenham (x0 y0 x1 y1)
  "List of (x . y) integer cells on the line from (X0,Y0) to (X1,Y1)."
  (let* ((x0 (round x0)) (y0 (round y0))
         (x1 (round x1)) (y1 (round y1))
         (dx (abs (- x1 x0)))
         (dy (- (abs (- y1 y0))))
         (sx (if (< x0 x1) 1 -1))
         (sy (if (< y0 y1) 1 -1))
         (err (+ dx dy))
         (x x0) (y y0)
         cells)
    (cl-loop
     do (push (cons x y) cells)
     until (and (= x x1) (= y y1))
     do (let ((e2 (* 2 err)))
          (when (>= e2 dy)
            (setq err (+ err dy) x (+ x sx)))
          (when (<= e2 dx)
            (setq err (+ err dx) y (+ y sy)))))
    (nreverse cells)))

(defun my/radar--geometry-rings (geom)
  "Return list of exterior rings; each ring is ((lon . lat) ...)."
  (when geom
    (let* ((type (or (my/radar--json-get geom 'type)
                     (my/radar--json-get geom "type")))
           (coords (or (my/radar--json-get geom 'coordinates)
                       (my/radar--json-get geom "coordinates"))))
      (cond
       ((member type '("Polygon" polygon))
        (list (mapcar (lambda (p) (cons (car p) (cadr p))) (car coords))))
       ((member type '("MultiPolygon" multipolygon))
        (mapcar (lambda (poly)
                  (mapcar (lambda (p) (cons (car p) (cadr p))) (car poly)))
                coords))
       (t nil)))))

(defun my/radar--point-in-ring-p (lon lat ring)
  "Ray-cast point-in-polygon for RING ((lon . lat) ...)."
  (let ((inside nil)
        (j (1- (length ring)))
        (i 0)
        (n (length ring)))
    (while (< i n)
      (let* ((pi (nth i ring))
             (pj (nth j ring))
             (xi (car pi)) (yi (cdr pi))
             (xj (car pj)) (yj (cdr pj)))
        (when (and (not (eq (> yi lat) (> yj lat)))
                   (< lon (+ xi (/ (* (- xj xi) (- lat yi))
                                   (max 1e-12 (- yj yi))))))
          (setq inside (not inside)))
        (setq j i i (1+ i))))
    inside))

(defun my/radar--stroke-ring (ring mode-pl cols rows grid layer)
  "Bresenham-stroke RING borders into GRID; LAYER is the char to write."
  (let* ((pts (mapcar (lambda (p)
                        (my/radar--project (car p) (cdr p) mode-pl cols rows))
                      ring))
         (n (length pts)))
    (dotimes (i (max 0 (1- n)))
      (let* ((a (nth i pts))
             (b (nth (1+ i) pts)))
        (dolist (cell (my/radar--bresenham (car a) (cdr a) (car b) (cdr b)))
          (let ((x (car cell)) (y (cdr cell)))
            (when (and (>= x 0) (< x cols) (>= y 0) (< y rows))
              (aset (aref grid y) x layer))))))))

(defun my/radar--fill-ring (ring mode-pl cols rows grid)
  "Mark land cells of RING with ?░ where still empty water."
  (let* ((projs (mapcar (lambda (p)
                          (my/radar--project (car p) (cdr p) mode-pl cols rows))
                        ring))
         (xs (mapcar #'car projs))
         (ys (mapcar #'cdr projs))
         (xmin (max 0 (floor (apply #'min xs))))
         (xmax (min (1- cols) (ceiling (apply #'max xs))))
         (ymin (max 0 (floor (apply #'min ys))))
         (ymax (min (1- rows) (ceiling (apply #'max ys))))
         (lat0 (plist-get mode-pl :lat-min))
         (lat1 (plist-get mode-pl :lat-max))
         (lon0 (plist-get mode-pl :lon-min))
         (lon1 (plist-get mode-pl :lon-max)))
    (cl-loop for y from ymin to ymax do
             (cl-loop for x from xmin to xmax do
                      (when (eq (aref (aref grid y) x) ?\s)
                        ;; Invert the same projection used by --project.
                        (let* ((fx (/ (+ x 0.5) (max 1.0 (1- cols))))
                               (fy (/ (+ y 0.5) (max 1.0 (1- rows))))
                               (lon (+ lon0 (* fx (- lon1 lon0))))
                               (lat (+ lat0 (* (- 1.0 fy) (- lat1 lat0)))))
                          (when (my/radar--point-in-ring-p lon lat ring)
                            (aset (aref grid y) x ?░))))))))

(defun my/radar--rasterize-features (features mode-pl cols rows)
  "Return ROWS vector of COLS-wide char vectors: water/land/borders."
  (let ((grid (make-vector rows nil)))
    (dotimes (y rows)
      (aset grid y (make-vector cols ?\s))) ; water
    (dolist (feat features)
      (let* ((geom (or (my/radar--json-get feat 'geometry)
                       (my/radar--json-get feat "geometry")))
             (rings (my/radar--geometry-rings geom)))
        (dolist (ring rings)
          (when (> (length ring) 2)
            (my/radar--fill-ring ring mode-pl cols rows grid)
            (my/radar--stroke-ring ring mode-pl cols rows grid ?█)))))
    grid))

(defun my/radar--build-map (alerts mode-pl)
  "Vector basemap + alert overlay. Returns propertized map lines."
  (let* ((size (my/radar--map-size mode-pl))
         (cols (car size))
         (rows (cdr size))
         (features (my/radar--ensure-geo mode-pl))
         (grid (if features
                   (my/radar--rasterize-features features mode-pl cols rows)
                 (let ((g (make-vector rows nil)))
                   (dotimes (y rows)
                     (aset g y (make-string cols ?·)))
                   g)))
         (meta (make-vector rows nil)))
    (setq my/radar-map-width cols
          my/radar-map-height rows)
    (dotimes (y rows) (aset meta y (make-vector cols nil)))
    ;; City markers
    (dolist (m (plist-get mode-pl :markers))
      (let* ((lab (nth 0 m))
             (lat (nth 1 m))
             (lon (nth 2 m))
             (cell (my/radar--lonlat-to-cell lon lat mode-pl cols rows)))
        (when cell
          (let ((x (car cell)) (y (cdr cell)))
            (aset (aref grid y) x ?+)
            (aset (aref meta y) x (list :city lab))))))
    ;; Alert markers (severity wins)
    (dolist (a alerts)
      (let* ((lon (plist-get a :lon))
             (lat (plist-get a :lat))
             (cell (and lon lat
                        (my/radar--lonlat-to-cell lon lat mode-pl cols rows))))
        (when cell
          (let* ((x (car cell)) (y (cdr cell))
                 (prev (aref (aref meta y) x))
                 (prev-rank (or (plist-get prev :rank) -1))
                 (rank (plist-get a :rank)))
            (when (>= rank prev-rank)
              (aset (aref grid y) x (aref (plist-get a :glyph) 0))
              (aset (aref meta y) x a))))))
    ;; Compose framed lines
    (let* ((inner (make-string cols ?─))
           (top (propertize (concat "╭" inner "╮") 'face 'my/radar-map-frame))
           (bot (propertize (concat "╰" inner "╯") 'face 'my/radar-map-frame))
           (lines (list top))
           (geo-note (if features
                         (format "vector basemap: %s (%d polygons)"
                                 (plist-get mode-pl :geo)
                                 (length features))
                       "vector basemap missing — run M-x my/radar-fetch-geo")))
      (dotimes (y rows)
        (let ((row (propertize "│" 'face 'my/radar-map-frame)))
          (dotimes (x cols)
            (let* ((ch (aref (aref grid y) x))
                   (info (aref (aref meta y) x))
                   (face (cond
                          ((plist-get info :event)
                           (my/radar--severity-face (plist-get info :severity)))
                          ((plist-get info :city) 'my/radar-map-marker)
                          ((eq ch ?█) 'my/radar-map-border)
                          ((eq ch ?░) 'my/radar-map-land)
                          ((eq ch ?+) 'my/radar-map-marker)
                          (t 'my/radar-map-water)))
                   (help (cond
                          ((plist-get info :event)
                           (format "%s (%s)\n%s"
                                   (plist-get info :event)
                                   (or (plist-get info :severity) "?")
                                   (plist-get info :area)))
                          ((plist-get info :city) (plist-get info :city))
                          ((eq ch ?█) "border")
                          (t nil)))
                   (s (propertize (string ch) 'face face)))
              (when help (setq s (propertize s 'help-echo help)))
              (setq row (concat row s))))
          (setq row (concat row (propertize "│" 'face 'my/radar-map-frame)))
          (push row lines)))
      (push bot lines)
      (push (propertize
             (format "  W %.1f°                          E %.1f°"
                     (plist-get mode-pl :lon-min)
                     (plist-get mode-pl :lon-max))
             'face 'my/radar-muted)
            lines)
      (push (propertize
             (format "  N %.1f°  ·  S %.1f°  ·  █ border  ░ land  + city  T/S/F storm  ! warning"
                     (plist-get mode-pl :lat-max)
                     (plist-get mode-pl :lat-min))
             'face 'my/radar-muted)
            lines)
      (push (propertize (concat "  " geo-note) 'face 'my/radar-muted) lines)
      (nreverse lines))))

;; ---------------------------------------------------------------------
;; SVG canvas — thin borders, filled land, shaded warnings, reflectivity
;; ---------------------------------------------------------------------

(defun my/radar--palette ()
  "Colors pulled from the loaded theme so dark/light both feel native."
  (cl-flet ((fa (face attr &optional fallback)
              (condition-case nil
                  (let ((c (and (facep face)
                                (face-attribute face attr nil t))))
                    (if (and c (stringp c) (not (eq c 'unspecified)))
                        c
                      fallback))
                (error fallback))))
    (let ((bg (fa 'default :background "#262624"))
          (fg (fa 'default :foreground "#FAFAF7"))
          (accent (fa 'link :foreground "#D97757")))
      ;; Land sits a half-step above water; never identical to canvas.
      (list :bg bg
            :bg-alt (fa 'region :background "#30302E")
            :land (fa 'region :background "#30302E")
            :border (fa 'my/radar-map-border :foreground accent)
            :water "#1A1A18"
            :muted (fa 'shadow :foreground "#8A8778")
            :fg fg
            :accent accent
            :red (fa 'error :foreground "#C4635A")
            :yellow (fa 'warning :foreground "#D4A857")
            :blue (fa 'font-lock-function-name-face :foreground "#6A9BC3")
            :green (fa 'success :foreground "#7B9E77")))))

(defun my/radar--sev-fill (sev)
  (pcase (and sev (downcase sev))
    ("extreme"  '("#C4635A" . 0.42))
    ("severe"   '("#D4A857" . 0.38))
    ("moderate" '("#D97757" . 0.32))
    (_          '("#6A9BC3" . 0.22))))

(defun my/radar--refl-color (intensity)
  "Map 0–1 intensity to a smooth Anthropic-friendly reflectivity ramp.
Dense multi-stop gradient (not neon TV radar): cool mist → sage →
gold → ochre → terracotta → deep red.  Extra stops keep storm cells
from banding into flat color blocks."
  (let* ((i (max 0.0 (min 1.0 intensity)))
         (stops '((0.00 . (52 68 92))
                  (0.10 . (62 96 128))
                  (0.20 . (58 120 130))
                  (0.30 . (70 138 112))
                  (0.40 . (96 152 96))
                  (0.50 . (150 168 88))
                  (0.60 . (190 158 72))
                  (0.70 . (210 132 64))
                  (0.80 . (208 100 62))
                  (0.90 . (196 72 64))
                  (1.00 . (168 48 58))))
         (lo (car stops))
         (hi (car (last stops))))
    (dolist (s stops)
      (when (<= (car s) i) (setq lo s))
      (when (and (>= (car s) i) (eq hi (car (last stops)))) (setq hi s)))
    (when (eq (car lo) (car hi))
      (setq hi (or (cadr (member lo stops)) lo)))
    (let* ((t0 (car lo)) (t1 (car hi))
           (u (if (= t0 t1) 0 (/ (- i t0) (max 1e-6 (- t1 t0)))))
           ;; Smoothstep ease so mid-ramp transitions feel continuous.
           (u (* u u (- 3.0 (* 2.0 u))))
           (a (cdr lo)) (b (cdr hi))
           (r (round (+ (nth 0 a) (* u (- (nth 0 b) (nth 0 a))))))
           (g (round (+ (nth 1 a) (* u (- (nth 1 b) (nth 1 a))))))
           (bl (round (+ (nth 2 a) (* u (- (nth 2 b) (nth 2 a)))))))
      (format "#%02x%02x%02x" r g bl))))

(defun my/radar--svg-dims (mode-pl)
  "Pixel (W . H) for the SVG canvas, aspect-corrected.
Width tracks the window when possible so the map isn't a postage
stamp on a wide frame."
  (let* ((char-w (max 7 (frame-char-width)))
         (win-px (condition-case nil
                     (* (window-body-width) char-w)
                   (error my/radar--svg-px-w)))
         (w (max 640 (min 1100 (min my/radar--svg-px-w (- win-px 48)))))
         (lat0 (plist-get mode-pl :lat-min))
         (lat1 (plist-get mode-pl :lat-max))
         (lon0 (plist-get mode-pl :lon-min))
         (lon1 (plist-get mode-pl :lon-max))
         (mid (/ (+ lat0 lat1) 2.0))
         (geo-w (* (- lon1 lon0) (max 0.25 (cos (* mid (/ float-pi 180.0))))))
         (geo-h (- lat1 lat0))
         (h (max 300 (min 560 (round (* w (/ geo-h geo-w)))))))
    (cons w h)))

(defun my/radar--svg-xy (lon lat mode-pl w h)
  "SVG pixel coords; north is up."
  (let* ((lat0 (plist-get mode-pl :lat-min))
         (lat1 (plist-get mode-pl :lat-max))
         (lon0 (plist-get mode-pl :lon-min))
         (lon1 (plist-get mode-pl :lon-max))
         (fx (/ (- lon lon0) (max 1e-9 (- lon1 lon0))))
         (fy (/ (- lat lat0) (max 1e-9 (- lat1 lat0)))))
    (cons (* fx w) (* (- 1.0 fy) h))))

(defun my/radar--ring-svg-points (ring mode-pl w h)
  "RING ((lon . lat)...) → list of (x . y) for svg-polygon."
  (mapcar (lambda (p)
            (my/radar--svg-xy (car p) (cdr p) mode-pl w h))
          ring))

(defun my/radar--feature-rings (feat)
  (my/radar--geometry-rings
   (or (my/radar--json-get feat 'geometry)
       (my/radar--json-get feat "geometry"))))

(defun my/radar--iem-wms-url (mode-pl pw ph)
  "Iowa State NEXRAD base-reflectivity WMS (we re-render the samples)."
  (format
   "https://mesonet.agron.iastate.edu/cgi-bin/wms/nexrad/n0q.cgi?SERVICE=WMS&VERSION=1.1.1&REQUEST=GetMap&LAYERS=nexrad-n0q-900913&STYLES=&SRS=EPSG:4326&BBOX=%s,%s,%s,%s&WIDTH=%d&HEIGHT=%d&FORMAT=image/png"
   (plist-get mode-pl :lon-min)
   (plist-get mode-pl :lat-min)
   (plist-get mode-pl :lon-max)
   (plist-get mode-pl :lat-max)
   pw ph))

(defun my/radar--sample-reflectivity-file (png-path gw gh)
  "Return a GH×GW intensity grid (list of lists, nil or 0.0–1.0) from PNG.
Uses Pillow + LANCZOS downsample.  Decodes typical NEXRAD N0Q palette
hues (cyan/green → yellow → orange → red → magenta) into a smooth
0–1 intensity, white/near-white/transparent = no echo."
  (let ((script
         (format
          "
from PIL import Image
import json
im = Image.open(%S).convert('RGBA')
# High-quality downsample so storm edges keep soft gradients
im = im.resize((%d, %d), Image.LANCZOS)
w, h = im.size
grid = []
for y in range(h):
    row = []
    for x in range(w):
        r, g, b, a = im.getpixel((x, y))
        if a < 18 or (r > 248 and g > 248 and b > 248):
            row.append(None); continue
        mx = max(r, g, b); mn = min(r, g, b)
        if mx < 28:
            row.append(None); continue
        # Decode NEXRAD-ish palette into continuous intensity.
        # Order roughly: cyan/blue light rain → green → yellow →
        # orange → red → magenta/hail cores.
        sat = (mx - mn) / max(1, mx)
        if r > 150 and b > 140 and g < 110:
            # magenta / purple extreme
            inten = 0.88 + 0.12 * (mx / 255.0)
        elif r >= g and r >= b and r > 140:
            # red → orange warm core
            warm = (r - 0.45 * g - 0.15 * b) / 255.0
            inten = 0.55 + 0.45 * max(0.0, min(1.0, warm + 0.15 * sat))
        elif g >= r and g >= b:
            # green / cyan light-moderate
            green_bias = (g - 0.35 * r - 0.20 * b) / 255.0
            inten = 0.12 + 0.40 * max(0.0, min(1.0, green_bias + 0.25 * (mx / 255.0)))
        elif r > 160 and g > 120 and b < 110:
            # yellow / gold moderate-heavy
            inten = 0.42 + 0.28 * ((r + g) / 510.0)
        else:
            # residual: brightness + saturation
            inten = 0.10 + 0.55 * (0.30 * r + 0.50 * g + 0.20 * b) / 255.0
            inten = min(1.0, inten + 0.12 * sat)
        row.append(round(min(1.0, max(0.04, inten)), 4))
    grid.append(row)
print(json.dumps(grid))
"
          png-path gw gh))
        (buf (generate-new-buffer " *radar-sample*")))
    (unwind-protect
        (let ((code (call-process "python3" nil buf nil "-c" script)))
          (when (eql code 0)
            (with-current-buffer buf
              (goto-char (point-min))
              (json-parse-buffer :object-type 'alist :array-type 'array))))
      (when (buffer-live-p buf) (kill-buffer buf)))))

(defcustom my/radar-refl-sample-cols 320
  "Horizontal cells when sampling base reflectivity.
Higher = finer storm structure and smoother gradients.  ~280–360 is
the quality sweet spot; above ~400 SVG paint cost grows quickly."
  :type 'integer :group 'my-weather)

(defcustom my/radar-refl-wms-width 640
  "Pixel width requested from the IEM NEXRAD WMS before resampling.
Should stay ≥ ~2× `my/radar-refl-sample-cols` for clean downsample."
  :type 'integer :group 'my-weather)

(defun my/radar--fetch-reflectivity (mode)
  "Async-fetch base reflectivity for MODE and rebuild when ready."
  (when my/radar--show-radar
    (let* ((mode-pl (my/radar--mode-plist mode))
           (dims (my/radar--svg-dims mode-pl))
           (aspect (/ (float (cdr dims)) (max 1.0 (float (car dims)))))
           ;; High-res WMS source, then fine sample grid for SVG cells.
           (pw (max 320 my/radar-refl-wms-width))
           (ph (max 140 (round (* pw aspect))))
           (gw (max 160 my/radar-refl-sample-cols))
           (gh (max 70 (round (* gw aspect))))
           (url (my/radar--iem-wms-url mode-pl pw ph))
           (png (expand-file-name
                 (format "radar-%s.png" mode) temporary-file-directory))
           (tok my/radar--fetch-token))
      (setq my/radar--refl-status "loading radar…")
      (make-process
       :name "radar-wms"
       :buffer nil
       :command (list "curl" "-sS" "--max-time" "45"
                      "-A" my/radar-user-agent "-o" png url)
       :sentinel
       (lambda (proc _ev)
         (when (and (eql (process-exit-status proc) 0)
                    (eql tok my/radar--fetch-token)
                    (file-readable-p png))
           (let ((grid (my/radar--sample-reflectivity-file png gw gh)))
             (when grid
               (puthash mode grid my/radar--refl-cache)
               (setq my/radar--refl-status "radar ready")
               (run-at-time 0 nil #'my/radar--render-if-visible)))))))))

(defun my/radar--grid-ref (grid y x)
  "Read intensity from GRID whether nested vectors or lists."
  (let ((row (if (vectorp grid) (aref grid y) (nth y grid))))
    (if (vectorp row) (aref row x) (nth x row))))

(defun my/radar--grid-dims (grid)
  (when grid
    (let* ((rows (length grid))
           (row0 (if (vectorp grid) (aref grid 0) (car grid)))
           (cols (length row0)))
      (cons cols rows))))

(defun my/radar--draw-reflectivity (svg mode-pl w h)
  "Paint sampled base reflectivity as soft SVG rects.
Cells slightly overlap so the heat reads as a continuous field
rather than a visible checkerboard at fine grid sizes.
Drawn *above* land fills so storms aren't greyed out by the basemap."
  (let* ((grid (gethash my/radar--mode my/radar--refl-cache))
         (dims (my/radar--grid-dims grid))
         (cols (car dims))
         (rows (cdr dims)))
    (when (and rows cols (> cols 0))
      ;; let* — ow/oh depend on cw/ch (parallel `let` void-variable crashed the timer).
      (let* ((cw (/ (float w) cols))
             (ch (/ (float h) rows))
             ;; Light overlap kills hairline gaps; smaller % at fine grids.
             (ow (* cw 1.08))
             (oh (* ch 1.08)))
        (dotimes (y rows)
          (dotimes (x cols)
            (let ((v (my/radar--grid-ref grid y x)))
              (when (numberp v)
                (svg-rectangle
                 svg
                 (* x cw) (* y ch)
                 (max 1.2 ow) (max 1.2 oh)
                 :fill (my/radar--refl-color v)
                 ;; On top of land: light rain stays translucent so
                 ;; geography shows through; cores go nearly solid.
                 :fill-opacity (min 0.88 (+ 0.22 (* 0.66 v)))
                 :stroke "none")))))))))

(defun my/radar--basemap-rings (mode-pl w h)
  "Project basemap rings to SVG point lists for MODE-PL."
  (let ((features (my/radar--ensure-geo mode-pl))
        (all-pts nil))
    (dolist (feat (or features ()))
      (dolist (ring (my/radar--feature-rings feat))
        (when (> (length ring) 2)
          (let ((pts (my/radar--ring-svg-points ring mode-pl w h)))
            (when (> (length pts) 2)
              (push pts all-pts))))))
    (nreverse all-pts)))

(defun my/radar--draw-land (svg rings colors)
  "Fill land polygons (under reflectivity). RINGS are SVG point lists."
  (let ((op (if my/radar--show-radar 0.88 0.95)))
    (dolist (pts rings)
      (svg-polygon svg pts
                   :fill (plist-get colors :land)
                   :fill-opacity op
                   :stroke "none"))))

(defun my/radar--draw-borders (svg rings colors)
  "Hairline state/county borders (above reflectivity)."
  (dolist (pts rings)
    (svg-polygon svg pts
                 :fill "none"
                 :stroke (plist-get colors :border)
                 :stroke-width 0.45
                 :stroke-opacity 0.90
                 :stroke-linejoin "round")))

(defun my/radar--draw-basemap (svg mode-pl w h colors)
  "Land fills then borders (no reflectivity sandwich)."
  (let ((rings (my/radar--basemap-rings mode-pl w h)))
    (my/radar--draw-land svg rings colors)
    (my/radar--draw-borders svg rings colors)))

(defun my/radar--draw-alerts (svg alerts mode-pl w h)
  "Shade warning polygons; severity sets fill color + opacity.
Only storm-scale / severe+ polygons are drawn on the map to reduce
visual noise (heat advisories were painting huge orange blobs)."
  (dolist (a alerts)
    (when (or (plist-get a :storm-p)
              (>= (plist-get a :rank) 3)
              (plist-get a :has-signature))
      (let* ((pair (my/radar--sev-fill (plist-get a :severity)))
             (fill (car pair))
             (op (min 0.40 (cdr pair)))
             (rings (plist-get a :rings)))
        (if rings
            (dolist (ring rings)
              (when (> (length ring) 2)
                (let ((pts (my/radar--ring-svg-points ring mode-pl w h)))
                  (when (> (length pts) 2)
                    (svg-polygon svg pts
                                 :fill fill
                                 :fill-opacity op
                                 :stroke fill
                                 :stroke-width 0.6
                                 :stroke-opacity 0.75
                                 :stroke-linejoin "round")))))
          (when (and (plist-get a :lon) (plist-get a :lat))
            (let ((xy (my/radar--svg-xy (plist-get a :lon) (plist-get a :lat)
                                        mode-pl w h)))
              (svg-circle svg (car xy) (cdr xy)
                          (if (plist-get a :storm-p) 5 3.5)
                          :fill fill :fill-opacity op
                          :stroke fill :stroke-width 0.5))))))))

(defun my/radar--draw-cities (svg mode-pl w h colors)
  (dolist (m (plist-get mode-pl :markers))
    (let* ((lab (nth 0 m))
           (xy (my/radar--svg-xy (nth 2 m) (nth 1 m) mode-pl w h)))
      (svg-circle svg (car xy) (cdr xy) 2.2
                  :fill (plist-get colors :fg)
                  :fill-opacity 0.85
                  :stroke (plist-get colors :bg)
                  :stroke-width 0.6)
      (svg-text svg lab
                :x (+ (car xy) 5)
                :y (+ (cdr xy) 3)
                :fill (plist-get colors :muted)
                :font-size 10
                :font-family "sans-serif"))))

(defun my/radar--build-svg (alerts mode-pl)
  "Compose the full colored SVG for MODE-PL + ALERTS."
  (let* ((dims (my/radar--svg-dims mode-pl))
         (w (car dims))
         (h (cdr dims))
         (colors (my/radar--palette))
         (svg (svg-create w h)))
    ;; Water / canvas
    (svg-rectangle svg 0 0 w h :fill (plist-get colors :water))
    ;; Subtle vignette frame
    (svg-rectangle svg 0.5 0.5 (- w 1) (- h 1)
                   :fill "none"
                   :stroke (plist-get colors :border)
                   :stroke-width 0.6
                   :stroke-opacity 0.35)
    ;; Layer order: land → reflectivity (on top of grey) → borders →
    ;; alerts → cities.  Heat used to paint *under* land@0.95 and looked
    ;; washed out over the US; borders stay above so geography reads.
    (let ((rings (my/radar--basemap-rings mode-pl w h)))
      (my/radar--draw-land svg rings colors)
      (when my/radar--show-radar
        (my/radar--draw-reflectivity svg mode-pl w h))
      (my/radar--draw-borders svg rings colors))
    (my/radar--draw-alerts svg alerts mode-pl w h)
    (my/radar--draw-cities svg mode-pl w h colors)
    svg))

(defun my/radar--insert-svg-map (alerts mode-pl)
  "Insert the SVG situation map (or ASCII fallback if SVG unavailable)."
  (if (and my/radar--use-svg (fboundp 'svg-create) (display-graphic-p))
      (let* ((svg (my/radar--build-svg alerts mode-pl))
             (img (svg-image svg :scale 1.0)))
        (insert-image img)
        (insert "\n")
        (insert (propertize
                 (format "  %s  ·  %s  ·  storm polygons only  ·  %s"
                         (plist-get mode-pl :geo)
                         (if my/radar--show-radar
                             (or my/radar--refl-status "radar")
                           "radar off")
                         (format-time-string "%-I:%M %p" (or my/radar--updated-at
                                                             (current-time))))
                 'face 'my/radar-muted))
        (insert "\n"))
    ;; Text fallback (batch / TTY)
    (dolist (ln (my/radar--build-map alerts mode-pl))
      (insert ln "\n"))))

(defun my/radar-toggle-radar-layer ()
  "Toggle base-reflectivity heat layer."
  (interactive)
  (setq my/radar--show-radar (not my/radar--show-radar))
  (when my/radar--show-radar
    (my/radar--fetch-reflectivity my/radar--mode))
  (my/radar-open)
  (message "Base reflectivity %s"
           (if my/radar--show-radar "on" "off")))

(defun my/radar-fetch-geo ()
  "Download / rebuild boundary GeoJSON under `my/radar-geo-dir'.
Normally the simplified files ship with the config; this rebuilds
them from public sources if missing or if you want a refresh."
  (interactive)
  (unless (file-directory-p my/radar-geo-dir)
    (make-directory my/radar-geo-dir t))
  (let* ((states-url (alist-get 'us-states my/radar-geo-sources))
         (counties-url (alist-get 'us-counties my/radar-geo-sources))
         (states-raw (expand-file-name "us-states-raw.json" temporary-file-directory))
         (counties-raw (expand-file-name "us-counties-raw.json" temporary-file-directory))
         (ua my/radar-user-agent))
    (message "radar: downloading US states…")
    (call-process "curl" nil nil nil "-sS" "-L" "--max-time" "60"
                  "-A" ua "-o" states-raw states-url)
    (message "radar: downloading US counties (large)…")
    (call-process "curl" nil nil nil "-sS" "-L" "--max-time" "120"
                  "-A" ua "-o" counties-raw counties-url)
    (call-process
     "python3" nil nil nil "-c"
     (format
      "
import json, os
def simp_ring(ring, max_pts):
    if len(ring) <= max_pts: return ring
    stride = max(1, (len(ring)-1)//max_pts)
    out = [ring[i] for i in range(0, len(ring)-1, stride)]
    if out[-1] != ring[-1]: out.append(ring[-1])
    if out[0] != out[-1]: out.append(list(out[0]))
    return out
def simp_geom(geom, max_pts):
    t, c = geom['type'], geom['coordinates']
    if t=='Polygon':
        return {'type':'Polygon','coordinates':[simp_ring(r,max_pts) for r in c]}
    if t=='MultiPolygon':
        return {'type':'MultiPolygon','coordinates':[[simp_ring(r,max_pts) for r in p] for p in c]}
    return geom
outdir = %S
states = json.load(open(%S))
out=[]
for f in states['features']:
    out.append({'type':'Feature','properties':{'name':f['properties'].get('name')},
                'geometry':simp_geom(f['geometry'], 48)})
json.dump({'type':'FeatureCollection','features':out}, open(os.path.join(outdir,'us-states.json'),'w'), separators=(',',':'))
counties=json.load(open(%S))
ny=[]; li=[]; keep={'Nassau','Suffolk','Queens','Kings','Bronx','New York','Richmond'}
for f in counties['features']:
    fid=str(f.get('id') or '')
    if not fid.startswith('36'): continue
    name=f['properties'].get('NAME') or fid
    feat={'type':'Feature','properties':{'name':name,'fips':fid},'geometry':simp_geom(f['geometry'], 64)}
    ny.append(feat)
    if name in keep: li.append(feat)
json.dump({'type':'FeatureCollection','features':ny}, open(os.path.join(outdir,'ny-counties.json'),'w'), separators=(',',':'))
json.dump({'type':'FeatureCollection','features':li}, open(os.path.join(outdir,'long-island.json'),'w'), separators=(',',':'))
print('ok', len(out), len(ny), len(li))
"
      my/radar-geo-dir states-raw counties-raw))
    (clrhash my/radar--geo-cache)
    (message "radar: geo cache rebuilt in %s" my/radar-geo-dir)
    (when (get-buffer my/radar-buffer-name)
      (my/radar-open))))

;; ---------------------------------------------------------------------
;; Alert list + detail
;; ---------------------------------------------------------------------

(defun my/radar--insert-mode-bar ()
  "Compact mode switcher: active mode highlighted, others muted."
  (let ((parts
         (cl-loop for spec in my/radar-modes
                  for key = (car spec)
                  for lab = (plist-get (cdr spec) :label)
                  for on = (eq key my/radar--mode)
                  collect (propertize (format "[%s]" lab)
                                      'face (if on 'my/radar-mode-on
                                              'my/radar-mode-off)))))
    (insert (mapconcat #'identity parts "  "))
    (insert "\n")))

(defun my/radar--insert-alert-row (alert idx selected &optional hide-sigs)
  "One compact alert row. Colored dot = severity; optional signature line."
  (let* ((sev (or (plist-get alert :severity) ""))
         (event (plist-get alert :event))
         (area (plist-get alert :area))
         (area-short (if (> (length area) 48)
                         (concat (substring area 0 45) "…")
                       area))
         (face (my/radar--severity-face sev))
         (dot (propertize "●" 'face face))
         (ev (propertize (truncate-string-to-width (or event "") 30 nil nil t)
                         'face (if selected 'my/radar-selected face)))
         (sv (propertize (truncate-string-to-width sev 8 nil nil t)
                         'face 'my/radar-muted))
         (ar (propertize area-short 'face 'my/radar-muted))
         (sigs (plist-get alert :signatures)))
    (insert (format " %s %s  %s  %s" dot ev sv ar) "\n")
    (when (and sigs (not hide-sigs))
      (insert (propertize (concat "    "
                                  (mapconcat #'identity sigs " · "))
                          'face 'my/radar-sig)
              "\n"))))

(defun my/radar--insert-detail (alert)
  "Compact selected-alert pane. Full NWS text is opt-in via `d'."
  (when alert
    (insert (my/radar--section-rule "Selected" my/radar--width) "\n")
    (insert (propertize (or (plist-get alert :headline)
                            (plist-get alert :event)
                            "")
                        'face 'my/radar-section)
            "\n")
    (insert (propertize
             (format "%s · %s · expires %s"
                     (or (plist-get alert :severity) "?")
                     (or (plist-get alert :area) "")
                     (or (plist-get alert :expires) "?"))
             'face 'my/radar-muted)
            "\n")
    (when (plist-get alert :signatures)
      (insert (propertize
               (concat "  "
                       (mapconcat #'identity
                                  (plist-get alert :signatures) " · "))
               'face 'my/radar-sig)
              "\n"))
    (if (and my/radar--show-detail (plist-get alert :description))
        (let* ((fill-column (max 40 (min 88 my/radar--width)))
               (text (with-temp-buffer
                       (insert (plist-get alert :description))
                       (fill-region (point-min) (point-max))
                       (buffer-string))))
          (insert "\n")
          (dolist (ln (split-string text "\n" t))
            (insert (propertize ln 'face 'my/radar-muted) "\n"))
          (insert (propertize "  d  hide discussion" 'face 'my/radar-muted) "\n"))
      (when (plist-get alert :description)
        (insert (propertize "  d  show discussion" 'face 'my/radar-muted) "\n")))
    (insert "\n")))

(defun my/radar--insert-summary (alerts)
  "One dense status line — chips, not a paragraph."
  (let* ((n (length alerts))
         (storms (seq-count (lambda (a) (plist-get a :storm-p)) alerts))
         (sig (seq-count (lambda (a) (plist-get a :has-signature)) alerts))
         (ext (seq-count (lambda (a) (= (plist-get a :rank) 4)) alerts))
         (sev (seq-count (lambda (a) (= (plist-get a :rank) 3)) alerts)))
    (insert (propertize
             (format "%d alerts   %d storms   %d signatures   %d extreme   %d severe"
                     n storms sig ext sev)
             'face 'my/radar-muted)
            "\n")))

(defun my/radar--windowed-alerts (alerts limit)
  "Return up to LIMIT alerts as (INDEX . ALERT), including selection.
Window slides with j/k so the selected row is always visible."
  (let* ((n (length alerts))
         (limit (min limit (max 1 n)))
         (sel (max 0 (min my/radar--selected (1- (max 1 n))))))
    (if (<= n limit)
        (cl-loop for a in alerts for i from 0 collect (cons i a))
      (let* ((half (/ limit 2))
             (start (max 0 (min (- n limit) (- sel half))))
             (end (+ start limit))
             (out nil)
             (i start))
        (while (< i end)
          (push (cons i (nth i alerts)) out)
          (setq i (1+ i)))
        (nreverse out)))))

(defun my/radar--insert-capped-list (title alerts &optional limit show-sigs)
  "Insert TITLE then a short window of ALERTS; remainder as one footer."
  (let* ((limit (or limit my/radar--list-limit))
         (n (length alerts))
         (window (and alerts (my/radar--windowed-alerts alerts limit)))
         (rest (max 0 (- n (length window)))))
    (insert (my/radar--section-rule
             (format "%s (%d)" title n) my/radar--width)
            "\n")
    (if (null alerts)
        (insert (propertize "  All quiet in this region.\n" 'face 'my/radar-muted))
      (dolist (cell window)
        (let ((i (car cell)) (a (cdr cell)))
          (my/radar--insert-alert-row a i (= i my/radar--selected) (not show-sigs))))
      (when (> rest 0)
        (insert (propertize
                 (format "  … +%d more not shown  ·  j/k to browse full set\n" rest)
                 'face 'my/radar-muted))))
    (insert "\n")))

;; ---------------------------------------------------------------------
;; Buffer
;; ---------------------------------------------------------------------

(defun my/radar--compute-width ()
  (setq my/radar--width
        (max 60 (min 100 (- (window-body-width) 4))))
  (setq my/radar-map-width
        (max 40 (min 80 (- my/radar--width 2)))))

(defun my/radar-open ()
  "Open or rebuild the native NWS radar / warnings buffer."
  (interactive)
  (let ((buf (get-buffer-create my/radar-buffer-name))
        (win (or (get-buffer-window my/radar-buffer-name) (selected-window))))
    (with-selected-window win
      (with-current-buffer buf
        (let ((inhibit-read-only t)
              (mode-pl (my/radar--mode-plist))
              (alerts (my/radar--visible-alerts)))
          (my/radar--compute-width)
          (erase-buffer)
          ;; Header
          (insert (propertize
                   (format "Radar desk  ·  %s"
                           (plist-get mode-pl :title))
                   'face 'my/radar-header)
                  "\n")
          (insert (propertize
                   (format "NWS active alerts  ·  %s  ·  %s"
                           (if my/radar--updated-at
                               (format-time-string "updated %-I:%M %p"
                                                   my/radar--updated-at)
                             "not yet fetched")
                           my/radar--status)
                   'face 'my/radar-muted)
                  "\n")
          (my/radar--insert-mode-bar)
          (insert "\n")

          (cond
           ((string-prefix-p "error" my/radar--status)
            (insert (propertize (concat "  " my/radar--status) 'face 'error) "\n")
            (insert (propertize "  Press r to retry." 'face 'my/radar-muted) "\n"))
           ((and (null my/radar--alerts)
                 (string-prefix-p "loading" my/radar--status))
            (insert (propertize "  Fetching active alerts…"
                                'face 'my/radar-muted) "\n"))
           (t
            (my/radar--insert-summary alerts)
            (insert "\n")
            ;; Map first — the product is the picture
            (insert (my/radar--section-rule "Map" my/radar--width) "\n")
            (my/radar--insert-svg-map alerts mode-pl)
            (insert "\n")
            (when (and my/radar--show-radar
                       (null (gethash my/radar--mode my/radar--refl-cache)))
              (my/radar--fetch-reflectivity my/radar--mode))
            ;; Compact strips — never dump 100+ rows
            (let ((storms (seq-filter (lambda (a) (plist-get a :has-signature))
                                      alerts)))
              (my/radar--insert-capped-list
               "Storm signatures" storms my/radar--sig-limit t))
            (my/radar--insert-capped-list
             "Warnings" alerts my/radar--list-limit nil)
            (when alerts
              (let ((sel (nth (max 0 (min my/radar--selected
                                          (1- (length alerts))))
                              alerts)))
                (my/radar--insert-detail sel)))))

          (insert (propertize
                   "1 CONUS  2 NY  3 LI   j/k select   d discussion   a advisories   R radar   r refresh   q quit"
                   'face 'my/radar-muted)
                  "\n")
          (my/radar-mode)
          (goto-char (point-min))))
      (switch-to-buffer buf)))
  (when (and (not (string= my/radar--status "ready"))
             (not (string-prefix-p "loading" my/radar--status)))
    (my/radar-refresh)))

;; ---------------------------------------------------------------------
;; Commands
;; ---------------------------------------------------------------------

(defun my/radar-set-mode (mode)
  (setq my/radar--mode mode
        my/radar--selected 0)
  (my/radar-open))

(defun my/radar-mode-conus () (interactive) (my/radar-set-mode 'conus))
(defun my/radar-mode-new-york () (interactive) (my/radar-set-mode 'new-york))
(defun my/radar-mode-long-island () (interactive) (my/radar-set-mode 'long-island))

(defun my/radar-next-alert ()
  (interactive)
  (let ((n (length (my/radar--visible-alerts))))
    (when (> n 0)
      (setq my/radar--selected (mod (1+ my/radar--selected) n))
      (my/radar-open))))

(defun my/radar-prev-alert ()
  (interactive)
  (let ((n (length (my/radar--visible-alerts))))
    (when (> n 0)
      (setq my/radar--selected (mod (1- my/radar--selected) n))
      (my/radar-open))))

(defun my/radar-toggle-advisories ()
  "Toggle inclusion of minor advisories (noisier national view)."
  (interactive)
  (setq my/radar--show-advisories (not my/radar--show-advisories))
  (setq my/radar--selected 0)
  (my/radar-open)
  (message "Advisories %s"
           (if my/radar--show-advisories "shown" "hidden (moderate+) ")))

(defun my/radar-toggle-detail ()
  "Toggle full NWS discussion for the selected alert."
  (interactive)
  (setq my/radar--show-detail (not my/radar--show-detail))
  (my/radar-open))

(define-derived-mode my/radar-mode special-mode "Radar"
  "Native NWS warning / storm-signature map."
  (setq buffer-read-only t
        truncate-lines t
        cursor-type nil)
  (display-line-numbers-mode -1)
  (evil-define-key '(normal motion) my/radar-mode-map
    (kbd "1") #'my/radar-mode-conus
    (kbd "2") #'my/radar-mode-new-york
    (kbd "3") #'my/radar-mode-long-island
    (kbd "j") #'my/radar-next-alert
    (kbd "k") #'my/radar-prev-alert
    (kbd "n") #'my/radar-next-alert
    (kbd "p") #'my/radar-prev-alert
    (kbd "a") #'my/radar-toggle-advisories
    (kbd "d") #'my/radar-toggle-detail
    (kbd "R") #'my/radar-toggle-radar-layer
    (kbd "r") #'my/radar-refresh
    (kbd "g") #'my/radar-refresh
    (kbd "G") #'my/radar-fetch-geo
    (kbd "q") #'quit-window))

(evil-define-key 'normal 'global (kbd "<leader>o r") #'my/radar-open)

(with-eval-after-load 'which-key
  (which-key-add-key-based-replacements "SPC o r" "radar desk"))

(unless my/radar--refresh-timer
  (setq my/radar--refresh-timer
        (run-at-time 5 my/radar-refresh-seconds #'my/radar-refresh)))

(provide 'init-radar)
;;; init-radar.el ends here
