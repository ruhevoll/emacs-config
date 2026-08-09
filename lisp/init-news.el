;;; init-news.el --- News desk (X/Nitter + RSS) -*- lexical-binding: t; -*-

;;; Commentary:
;; Aggregates headlines from watched X accounts (via Nitter RSS) plus a
;; few site feeds, in the same Anthropic desk style as mail/radar.
;;
;; Categories:
;;   Middle East  — @FaytuksNetwork @hey_itsmyturn
;;   News         — @FoxNews @CNN @ABC
;;   Economy      — @CNBC @FoxBusiness
;;   Crypto       — @CoinDesk @DigitalAssets + crypto.news RSS
;;
;;   SPC o n     open desk
;;   1–4 / a     category chips
;;   U / g       refresh feeds
;;   RET         open item in browser
;;   j/k         move
;;
;; Cache: ~/.cache/emacs-news/items.json
;; Secretary reads the same cache for "latest headlines" context.

;;; Code:

(require 'cl-lib)
(require 'seq)
(require 'subr-x)
(require 'json)
(require 'url-util)

(defconst my/news-buffer-name "*news*")

(defgroup my-news nil
  "News desk."
  :group 'applications)

(defcustom my/news-nitter-base "https://nitter.net"
  "Nitter instance used for X account RSS (…/HANDLE/rss)."
  :type 'string
  :group 'my-news)

(defcustom my/news-max-per-source 15
  "Max items kept per source after a fetch."
  :type 'integer
  :group 'my-news)

(defcustom my/news-list-limit 40
  "Max rows on the desk list."
  :type 'integer
  :group 'my-news)

(defcustom my/news-user-agent
  "emacs-news-desk/1.0 (personal; Nitter RSS)"
  "User-Agent for feed fetches."
  :type 'string
  :group 'my-news)

(defconst my/news-sources
  '((:id "faytuks" :label "FaytuksNetwork" :handle "FaytuksNetwork"
     :category middle-east :kind nitter)
    (:id "heyitsmyturn" :label "hey_itsmyturn" :handle "hey_itsmyturn"
     :category middle-east :kind nitter)
    (:id "foxnews" :label "Fox News" :handle "FoxNews"
     :category news :kind nitter)
    (:id "cnn" :label "CNN" :handle "CNN"
     :category news :kind nitter)
    (:id "abc" :label "ABC" :handle "ABC"
     :category news :kind nitter)
    (:id "cnbc" :label "CNBC" :handle "CNBC"
     :category economy :kind nitter)
    (:id "foxbiz" :label "Fox Business" :handle "FoxBusiness"
     :category economy :kind nitter)
    (:id "coindesk" :label "CoinDesk" :handle "CoinDesk"
     :category crypto :kind nitter)
    (:id "digitalassets" :label "DigitalAssets" :handle "DigitalAssets"
     :category crypto :kind nitter)
    (:id "cryptonews" :label "crypto.news" :handle nil
     :category crypto :kind rss
     :url "https://crypto.news/feed/"))
  "Feed source table.")

(defconst my/news-categories
  '((all . "All")
    (middle-east . "Middle East")
    (news . "News")
    (economy . "Economy")
    (crypto . "Crypto")))

(defvar my/news--category 'all)
(defvar my/news--items nil
  "List of plists: :title :link :date :source :category :id :summary.")
(defvar my/news--selected 0)
(defvar my/news--status "idle")
(defvar my/news--last-fetch nil)
(defvar my/news--width 80)
(defvar my/news--fetch-token 0)
(defvar my/news--pending 0)

(defconst my/news-cache-dir
  (expand-file-name "emacs-news"
                    (or (getenv "XDG_CACHE_HOME")
                        (expand-file-name ".cache" (getenv "HOME")))))

(defconst my/news-cache-file
  (expand-file-name "items.json" my/news-cache-dir))

;; ---------------------------------------------------------------------
;; Faces
;; ---------------------------------------------------------------------

(defface my/news-header '((t :inherit bold :height 1.15))
  "Title.")
(defface my/news-muted '((t :foreground "#8A8778"))
  "Secondary.")
(defface my/news-chip-on '((t :foreground "#D97757" :weight bold))
  "Active chip.")
(defface my/news-chip-off '((t :foreground "#8A8778"))
  "Inactive chip.")
(defface my/news-source '((t :foreground "#6A9BC3"))
  "Source column.")
(defface my/news-title '((t :foreground "#FAFAF7"))
  "Headline.")
(defface my/news-date '((t :foreground "#8A8778"))
  "Date.")
(defface my/news-section '((t :foreground "#D97757" :weight bold))
  "Section.")
(defface my/news-ok '((t :foreground "#7B9E77"))
  "OK.")
(defface my/news-warn '((t :foreground "#D4A857" :weight bold))
  "Warn.")

;; ---------------------------------------------------------------------
;; Sources / URLs
;; ---------------------------------------------------------------------

(defun my/news--source-url (src)
  (pcase (plist-get src :kind)
    ('nitter
     (format "%s/%s/rss"
             (string-trim-right my/news-nitter-base "/")
             (plist-get src :handle)))
    ('rss (plist-get src :url))
    (_ nil)))

(defun my/news--source-by-id (id)
  (cl-find id my/news-sources :key (lambda (s) (plist-get s :id)) :test #'equal))

;; ---------------------------------------------------------------------
;; Fetch + parse (python)
;; ---------------------------------------------------------------------

(defun my/news--parse-script ()
  "Python: stdin XML → JSON list of {title,link,date,summary}."
  "import sys, json, re
from xml.etree import ElementTree as ET
from email.utils import parsedate_to_datetime
from datetime import timezone

def text(el):
    if el is None or el.text is None:
        return ''
    return re.sub(r'\\s+', ' ', el.text).strip()

raw = sys.stdin.buffer.read()
if not raw:
    print('[]'); raise SystemExit
# strip default NS for easier findall
raw = re.sub(br'xmlns=\"[^\"]+\"', b'', raw, count=1)
try:
    root = ET.fromstring(raw)
except Exception:
    print('[]'); raise SystemExit
items = []
for it in root.findall('.//item')[:80]:
    title = text(it.find('title'))
    link = text(it.find('link'))
    pub = text(it.find('pubDate')) or text(it.find('date'))
    desc = text(it.find('description'))
    # strip tags from description
    desc = re.sub(r'<[^>]+>', ' ', desc)
    desc = re.sub(r'\\s+', ' ', desc).strip()[:280]
    epoch = None
    if pub:
        try:
            dt = parsedate_to_datetime(pub)
            if dt.tzinfo is None:
                dt = dt.replace(tzinfo=timezone.utc)
            epoch = int(dt.timestamp())
        except Exception:
            epoch = None
    if title or link:
        items.append({'title': title or '(no title)',
                      'link': link,
                      'date': pub,
                      'epoch': epoch,
                      'summary': desc})
print(json.dumps(items))
")

(defun my/news--parse-rss-file (path)
  "Parse RSS file at PATH → list of alists."
  (when (and path (file-readable-p path))
    (let ((buf (generate-new-buffer " *news-parse*")))
      (unwind-protect
          (with-temp-buffer
            (insert-file-contents path)
            (let ((code
                   (call-process-region
                    (point-min) (point-max)
                    "python3" nil buf nil
                    "-c" (my/news--parse-script))))
              (when (eql code 0)
                (with-current-buffer buf
                  (goto-char (point-min))
                  (ignore-errors
                    (json-parse-buffer :object-type 'alist
                                       :array-type 'list
                                       :null-object nil
                                       :false-object nil))))))
        (when (buffer-live-p buf) (kill-buffer buf))))))

(defun my/news--normalize-item (src raw)
  "SRC plist + RAW alist → desk item plist."
  (let* ((title (or (alist-get 'title raw)
                    (alist-get "title" raw nil nil #'equal)
                    "(no title)"))
         (link (or (alist-get 'link raw)
                   (alist-get "link" raw nil nil #'equal)
                   ""))
         (date (or (alist-get 'date raw)
                   (alist-get "date" raw nil nil #'equal)
                   ""))
         (epoch (or (alist-get 'epoch raw)
                    (alist-get "epoch" raw nil nil #'equal)))
         (summary (or (alist-get 'summary raw)
                      (alist-get "summary" raw nil nil #'equal)
                      ""))
         ;; Prefer x.com links over nitter for opening
         (link (replace-regexp-in-string
                "https?://nitter\\.[^/]+/"
                "https://x.com/"
                (or link "") t t))
         (link (replace-regexp-in-string "#m\\'" "" link)))
    (list :title title
          :link link
          :date date
          :epoch epoch
          :summary summary
          :source (plist-get src :label)
          :source-id (plist-get src :id)
          :category (plist-get src :category)
          :id (format "%s|%s" (plist-get src :id) (sxhash-equal (concat title link))))))

(defun my/news--merge-items (batches)
  "Merge list-of-lists of items; dedupe by title+source; sort by epoch."
  (let ((seen (make-hash-table :test 'equal))
        (out nil))
    (dolist (batch batches)
      (dolist (it batch)
        (let ((key (format "%s|%s"
                           (plist-get it :source-id)
                           (downcase (or (plist-get it :title) "")))))
          (unless (gethash key seen)
            (puthash key t seen)
            (push it out)))))
    (setq out
          (sort out
                (lambda (a b)
                  (> (or (plist-get a :epoch) 0)
                     (or (plist-get b :epoch) 0)))))
    out))

(defun my/news--save-cache ()
  (make-directory my/news-cache-dir t)
  (let ((payload
         `((fetched . ,(and my/news--last-fetch
                            (float-time my/news--last-fetch)))
           (items . ,(mapcar
                      (lambda (it)
                        `((title . ,(plist-get it :title))
                          (link . ,(plist-get it :link))
                          (date . ,(plist-get it :date))
                          (epoch . ,(plist-get it :epoch))
                          (summary . ,(plist-get it :summary))
                          (source . ,(plist-get it :source))
                          (source-id . ,(plist-get it :source-id))
                          (category . ,(symbol-name (plist-get it :category)))
                          (id . ,(plist-get it :id))))
                      my/news--items)))))
    (with-temp-file my/news-cache-file
      (insert (json-encode payload)))))

(defun my/news--load-cache ()
  (when (file-readable-p my/news-cache-file)
    (with-temp-buffer
      (insert-file-contents my/news-cache-file)
      (goto-char (point-min))
      (let* ((data (ignore-errors
                     (json-parse-buffer :object-type 'alist
                                        :array-type 'list
                                        :null-object nil
                                        :false-object nil)))
             (items (alist-get 'items data))
             (fetched (alist-get 'fetched data)))
        (when (numberp fetched)
          (setq my/news--last-fetch (seconds-to-time fetched)))
        (setq my/news--items
              (mapcar
               (lambda (raw)
                 (list :title (alist-get 'title raw)
                       :link (alist-get 'link raw)
                       :date (alist-get 'date raw)
                       :epoch (alist-get 'epoch raw)
                       :summary (alist-get 'summary raw)
                       :source (alist-get 'source raw)
                       :source-id (alist-get 'source-id raw)
                       :category (intern (or (alist-get 'category raw) "news"))
                       :id (alist-get 'id raw)))
               (or items ())))))))

(defun my/news--fetch-one-done (token src tmp batches-box done-box total)
  "Handle completion of one feed fetch."
  (when (eql token my/news--fetch-token)
    (let ((parsed nil))
      (when (file-readable-p tmp)
        (setq parsed
              (mapcar (lambda (r) (my/news--normalize-item src r))
                      (or (my/news--parse-rss-file tmp) ()))))
      (ignore-errors (delete-file tmp))
      (when parsed
        (setcar batches-box (cons parsed (car batches-box))))
      (setcar done-box (1+ (car done-box)))
      (let ((done (car done-box)))
        (setq my/news--pending (- total done)
              my/news--status
              (if (< done total)
                  (format "fetching %d/%d…" done total)
                "indexing…"))
        (when (>= done total)
          (setq my/news--items (my/news--merge-items (car batches-box))
                my/news--last-fetch (current-time)
                my/news--status
                (format "ready · %d headlines" (length my/news--items))
                my/news--selected 0)
          (my/news--save-cache)
          (run-at-time
           0 nil
           (lambda ()
             (when (get-buffer-window my/news-buffer-name)
               (my/news-open))
             (message "News: %d headlines" (length my/news--items)))))))))

(defun my/news-refresh (&optional interactive)
  "Fetch all configured feeds asynchronously."
  (interactive "p")
  (setq my/news--fetch-token (1+ my/news--fetch-token)
        my/news--pending (length my/news-sources)
        my/news--status
        (format "fetching 0/%d…" (length my/news-sources)))
  (when interactive (my/news-open))
  (let* ((token my/news--fetch-token)
         (total (length my/news-sources))
         (batches-box (list nil))
         (done-box (list 0)))
    (dolist (src my/news-sources)
      (let* ((url (my/news--source-url src))
             (tmp (make-temp-file
                   (format "news-%s-" (plist-get src :id)) nil ".xml"))
             (src src)
             (tmp tmp))
        (make-process
         :name (format "news-%s" (plist-get src :id))
         :buffer nil
         :command (list "curl" "-sS" "-L" "--max-time" "20"
                        "-A" my/news-user-agent "-o" tmp url)
         :sentinel
         (lambda (proc _ev)
           (when (memq (process-status proc) '(exit signal))
             (my/news--fetch-one-done
              token src tmp batches-box done-box total))))))))

;; ---------------------------------------------------------------------
;; Filtering + secretary export
;; ---------------------------------------------------------------------

(defun my/news--filtered-items ()
  (let ((items my/news--items))
    (unless (eq my/news--category 'all)
      (setq items
            (cl-remove-if-not
             (lambda (it) (eq (plist-get it :category) my/news--category))
             items)))
    (seq-take items my/news-list-limit)))

(defun my/news-context-for-secretary (&optional limit)
  "Plain-text recent headlines for the secretary system prompt.
Each item includes its date and (when the feed provided one) a
HTML-stripped summary snippet, not just the bare title, so a briefing
can actually say something about *what happened*, not just headline
list titles -- see `my/news--parse-script''s server-side tag-stripping."
  (unless my/news--items
    (my/news--load-cache))
  (let* ((limit (or limit 24))
         (items (seq-take (or my/news--items ()) limit))
         (by-cat (make-hash-table :test 'eq)))
    (dolist (it items)
      (push it (gethash (plist-get it :category) by-cat)))
    (if (null items)
        "No news headlines cached yet (open News desk and press U)."
      (let ((lines
             (list (format "Latest headlines (%d cached, showing %d):"
                           (length my/news--items) (length items)))))
        (dolist (cat '(middle-east news economy crypto))
          (let ((chunk (gethash cat by-cat)))
            (when chunk
              (push (format "  [%s]" (or (alist-get cat my/news-categories)
                                         cat))
                    lines)
              (dolist (it (seq-take (nreverse chunk) 8))
                (let ((summary (plist-get it :summary))
                      (date (plist-get it :date)))
                  (push (format "    - (%s%s) %s%s"
                                (plist-get it :source)
                                (if (and date (not (string-empty-p date)))
                                    (format ", %s" date)
                                  "")
                                (plist-get it :title)
                                (if (and summary (not (string-empty-p summary)))
                                    (format "\n      %s" summary)
                                  ""))
                        lines))))))
        (mapconcat #'identity (nreverse lines) "\n")))))

;; ---------------------------------------------------------------------
;; UI
;; ---------------------------------------------------------------------

(defun my/news--chip (label on)
  (propertize (format " %s " label)
              'face (if on 'my/news-chip-on 'my/news-chip-off)))

(defun my/news--compute-width ()
  (setq my/news--width
        (max 64 (min 110 (- (window-body-width) 2)))))

(defun my/news--fmt-date (it)
  (let ((epoch (plist-get it :epoch)))
    (if (numberp epoch)
        (let* ((tt (seconds-to-time epoch))
               (days (/ (float-time (time-subtract (current-time) tt)) 86400.0)))
          (cond
           ((< days 1) (format-time-string "%-I:%M %p" tt))
           ((< days 2) "yesterday")
           ((< days 7) (format-time-string "%a" tt))
           (t (format-time-string "%b %-d" tt))))
      (or (plist-get it :date) ""))))

(defun my/news--insert-header (visible)
  (insert (propertize "News desk" 'face 'my/news-header)
          (propertize
           (format "  ·  %s  ·  %s"
                   my/news--status
                   (if my/news--last-fetch
                       (format-time-string "fetched %-I:%M %p"
                                           my/news--last-fetch)
                     "not fetched"))
           'face 'my/news-muted)
          "\n")
    (insert (propertize
             (format "  %d shown  ·  X via Nitter RSS + crypto.news"
                     (length visible))
             'face 'my/news-muted)
            "\n\n")
    (insert (propertize "  " 'face 'my/news-muted)
            (my/news--chip "All" (eq my/news--category 'all))
            (my/news--chip "Mideast" (eq my/news--category 'middle-east))
            (my/news--chip "News" (eq my/news--category 'news))
            (my/news--chip "Economy" (eq my/news--category 'economy))
            (my/news--chip "Crypto" (eq my/news--category 'crypto))
            (propertize "   1–4 a   U refresh   RET open   j/k   q"
                        'face 'my/news-muted)
            "\n\n"))

(defun my/news--insert-list (visible)
  (insert (propertize
           (concat (make-string 4 ?─) "  "
                   (or (alist-get my/news--category my/news-categories) "Feed")
                   "  " (make-string 4 ?─))
           'face 'my/news-section)
          "\n")
  (cond
   ((null visible)
    (insert (propertize
             "  No headlines yet.  Press U to fetch feeds.\n"
             'face 'my/news-muted)))
   (t
    (let* ((i 0)
           (src-w 14)
           (date-w 10)
           (title-w (max 24 (- my/news--width src-w date-w 8))))
      (dolist (it visible)
        (let* ((sel (= i my/news--selected))
               (mark (if sel "▸ " "  "))
               (src (truncate-string-to-width
                     (or (plist-get it :source) "?") src-w 0 ?\s t))
               (title (truncate-string-to-width
                       (or (plist-get it :title) "") title-w 0 nil t))
               (date (truncate-string-to-width
                      (my/news--fmt-date it) date-w 0 ?\s t)))
          (insert
           (propertize mark 'face (if sel 'my/news-chip-on 'my/news-muted))
           (propertize src 'face 'my/news-source)
           "  "
           (propertize title 'face (if sel 'my/news-chip-on 'my/news-title))
           "  "
           (propertize date 'face 'my/news-date)
           "\n")
          (setq i (1+ i))))))))

(defun my/news-open (&optional keep-sel)
  "Open or rebuild the news desk.
With an empty cache, kicks off a background fetch automatically."
  (interactive)
  (unless my/news--items
    (my/news--load-cache))
  (when (and (null my/news--items)
             (not (string-prefix-p "fetching" my/news--status)))
    (setq my/news--status "fetching…")
    ;; First open with no cache: pull feeds without requiring U.
    (run-at-time 0 nil #'my/news-refresh))
  (let* ((visible (my/news--filtered-items))
         (buf (get-buffer-create my/news-buffer-name))
         (win (or (get-buffer-window my/news-buffer-name) (selected-window))))
    (unless keep-sel
      (setq my/news--selected
            (min my/news--selected (max 0 (1- (length visible))))))
    (when (and visible (>= my/news--selected (length visible)))
      (setq my/news--selected 0))
    (with-selected-window win
      (with-current-buffer buf
        (let ((inhibit-read-only t))
          (my/news--compute-width)
          (erase-buffer)
          (my/news--insert-header visible)
          (my/news--insert-list visible)
          (my/news-mode)
          (goto-char (point-min))))
      (switch-to-buffer buf))))

;; ---------------------------------------------------------------------
;; Commands
;; ---------------------------------------------------------------------

(defun my/news-set-category (cat)
  (setq my/news--category cat
        my/news--selected 0)
  (my/news-open))

(defun my/news-cat-all () (interactive) (my/news-set-category 'all))
(defun my/news-cat-me () (interactive) (my/news-set-category 'middle-east))
(defun my/news-cat-news () (interactive) (my/news-set-category 'news))
(defun my/news-cat-econ () (interactive) (my/news-set-category 'economy))
(defun my/news-cat-crypto () (interactive) (my/news-set-category 'crypto))

(defun my/news-next ()
  (interactive)
  (let ((n (length (my/news--filtered-items))))
    (when (> n 0)
      (setq my/news--selected (mod (1+ my/news--selected) n))
      (my/news-open t))))

(defun my/news-prev ()
  (interactive)
  (let ((n (length (my/news--filtered-items))))
    (when (> n 0)
      (setq my/news--selected (mod (1- my/news--selected) n))
      (my/news-open t))))

(defun my/news-open-selected ()
  (interactive)
  (let* ((vis (my/news--filtered-items))
         (it (nth my/news--selected vis))
         (link (and it (plist-get it :link))))
    (if (and link (not (string-empty-p link)))
        (browse-url link)
      (message "No link"))))

(define-derived-mode my/news-mode special-mode "News"
  "News desk."
  (setq buffer-read-only t truncate-lines t)
  (display-line-numbers-mode -1)
  (hl-line-mode 1)
  (when (fboundp 'evil-define-key)
    (evil-define-key '(normal motion) my/news-mode-map
      (kbd "a") #'my/news-cat-all
      (kbd "1") #'my/news-cat-me
      (kbd "2") #'my/news-cat-news
      (kbd "3") #'my/news-cat-econ
      (kbd "4") #'my/news-cat-crypto
      (kbd "U") #'my/news-refresh
      (kbd "g") #'my/news-open
      (kbd "r") #'my/news-open
      (kbd "j") #'my/news-next
      (kbd "k") #'my/news-prev
      (kbd "n") #'my/news-next
      (kbd "p") #'my/news-prev
      (kbd "RET") #'my/news-open-selected
      (kbd "q") #'quit-window)))

(when (fboundp 'evil-define-key)
  (evil-define-key 'normal 'global (kbd "<leader>o n") #'my/news-open))

;; Load cache at require time (cheap).
(my/news--load-cache)

(provide 'init-news)
;;; init-news.el ends here
