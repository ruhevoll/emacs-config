;;; init-2048.el --- A native 2048 clone -*- lexical-binding: t; -*-

;;; Commentary:
;; The classic sliding-tile game, box-drawn in the same visual
;; language as the rest of this config instead of default
;; Emacs-game ugliness.
;;
;; Board = a 4x4 vector of 4-int row-vectors, 0 meaning empty. All
;; four directions reduce to the same row-slide-and-merge primitive
;; via transpose/reverse, the standard trick:
;;   left  = slide directly
;;   right = reverse rows, slide, reverse back
;;   up    = transpose, slide, transpose back
;;   down  = transpose, reverse rows, slide, reverse rows, transpose
;; (undo transforms in the reverse order they were applied).
;;
;; Tile color is a continuous ramp keyed by log2(value), the same
;; smoothstep-interpolated-stops trick as the radar module's
;; reflectivity ramp -- just walking a different exponent.

;;; Code:

(require 'cl-lib)
(require 'seq)

(defconst my/2048-buffer-name "*2048*")
(defconst my/2048-best-file (locate-user-emacs-file "2048-best")
  "Plain-text file holding the best score across sessions.")

(defconst my/2048--cell-w 6 "Character width of one board cell.")
(defconst my/2048--cell-h 3 "Character height of one board cell.")

;; ---------------------------------------------------------------------
;; State
;; ---------------------------------------------------------------------

(defvar my/2048--board nil "4x4 vector of 4-int row-vectors, 0 = empty.")
(defvar my/2048--score 0)
(defvar my/2048--best 0)
(defvar my/2048--game-over nil)
(defvar my/2048--won nil "Non-nil once a 2048 tile has been made.")
(defvar my/2048--undo nil "(PREV-BOARD . PREV-SCORE) snapshot, or nil.")

;; ---------------------------------------------------------------------
;; Faces
;; ---------------------------------------------------------------------

(defface my/2048-header
  '((t :inherit dashboard-banner-logo-title))
  "2048 buffer title.")

(defface my/2048-muted
  '((t :inherit dashboard-no-items-face))
  "Secondary 2048 text.")

(defface my/2048-border
  '((t :inherit dashboard-card-border))
  "Box-drawing around the 2048 grid.")

(defface my/2048-empty
  '((t :inherit shadow))
  "An empty cell.")

(defface my/2048-game-over
  '((t :inherit error :weight bold))
  "Game-over banner.")

(defface my/2048-win
  '((t :inherit success :weight bold))
  "\"You made 2048\" banner.")

;; ---------------------------------------------------------------------
;; Board mechanics
;; ---------------------------------------------------------------------

(defun my/2048--slide-merge (row-list)
  "Slide+merge ROW-LIST (list of 4 ints, 0 = empty) toward the left.
Return (NEW-LIST . SCORE-GAINED)."
  (let ((nums (delq 0 (copy-sequence row-list)))
        (result nil) (score 0))
    (while nums
      (let ((a (pop nums)))
        (if (and nums (= a (car nums)))
            (progn (push (* a 2) result)
                   (setq score (+ score (* a 2)))
                   (pop nums))
          (push a result))))
    (setq result (nreverse result))
    (while (< (length result) 4) (setq result (append result '(0))))
    (cons result score)))

(defun my/2048--apply-left (board)
  "Slide+merge every row of BOARD left. Return (NEW-BOARD . SCORE)."
  (let ((score 0) rows)
    (dotimes (r 4)
      (let* ((res (my/2048--slide-merge (append (aref board r) nil))))
        (push (vconcat (car res)) rows)
        (setq score (+ score (cdr res)))))
    (cons (apply #'vector (nreverse rows)) score)))

(defun my/2048--reverse-rows (board)
  (apply #'vector
         (seq-map (lambda (row) (vconcat (reverse (append row nil)))) board)))

(defun my/2048--transpose (board)
  (apply #'vector
         (mapcar (lambda (c)
                   (apply #'vector
                          (mapcar (lambda (r) (aref (aref board r) c)) '(0 1 2 3))))
                 '(0 1 2 3))))

(defun my/2048--move (board dir)
  "Return (NEW-BOARD . SCORE-GAINED) for DIR (one of left/right/up/down)."
  (pcase dir
    ('left (my/2048--apply-left board))
    ('right
     (let* ((res (my/2048--apply-left (my/2048--reverse-rows board))))
       (cons (my/2048--reverse-rows (car res)) (cdr res))))
    ('up
     (let* ((res (my/2048--apply-left (my/2048--transpose board))))
       (cons (my/2048--transpose (car res)) (cdr res))))
    ('down
     (let* ((res (my/2048--apply-left
                  (my/2048--reverse-rows (my/2048--transpose board)))))
       (cons (my/2048--transpose (my/2048--reverse-rows (car res))) (cdr res))))))

(defun my/2048--empty-cells (board)
  (let (cells)
    (dotimes (r 4)
      (dotimes (c 4)
        (when (zerop (aref (aref board r) c)) (push (cons r c) cells))))
    cells))

(defun my/2048--spawn (board)
  "Place a new 2 (90%) or 4 (10%) tile in a random empty cell of BOARD."
  (let ((cells (my/2048--empty-cells board)))
    (when cells
      (let* ((cell (nth (random (length cells)) cells))
             (val (if (< (random 10) 9) 2 4)))
        (aset (aref board (car cell)) (cdr cell) val))))
  board)

(defun my/2048--clone-board (board)
  (apply #'vector (mapcar #'copy-sequence (append board nil))))

(defun my/2048--new-board ()
  (let ((b (apply #'vector (cl-loop repeat 4 collect (make-vector 4 0)))))
    (my/2048--spawn b)
    (my/2048--spawn b)
    b))

(defun my/2048--moves-available-p (board)
  (or (my/2048--empty-cells board)
      (seq-some (lambda (dir) (not (equal board (car (my/2048--move board dir)))))
                '(left right up down))))

(defun my/2048--has-2048-p (board)
  (seq-some (lambda (row) (seq-some (lambda (v) (>= v 2048)) row)) board))

;; ---------------------------------------------------------------------
;; Persistence
;; ---------------------------------------------------------------------

(defun my/2048--load-best ()
  (setq my/2048--best
        (or (and (file-readable-p my/2048-best-file)
                 (ignore-errors
                   (with-temp-buffer
                     (insert-file-contents my/2048-best-file)
                     (string-to-number (string-trim (buffer-string))))))
            0)))

(defun my/2048--save-best ()
  (ignore-errors
    (with-temp-file my/2048-best-file
      (insert (number-to-string my/2048--best)))))

;; ---------------------------------------------------------------------
;; Color ramp (same smoothstep-over-stops trick as the radar module's
;; reflectivity ramp, keyed by log2(value) instead of storm intensity)
;; ---------------------------------------------------------------------

(defun my/2048--tile-color (value)
  (when (> value 0)
    (let* ((i (max 0.0 (min 1.0 (/ (log value 2) 11.0))))
           (stops '((0.00 . (58 92 120))
                    (0.15 . (70 138 112))
                    (0.30 . (96 152 96))
                    (0.45 . (150 168 88))
                    (0.60 . (190 158 72))
                    (0.75 . (210 132 64))
                    (0.90 . (208 100 62))
                    (1.00 . (196 72 64))))
           (lo (car stops)) (hi (car (last stops))))
      (dolist (s stops)
        (when (<= (car s) i) (setq lo s))
        (when (and (>= (car s) i) (eq hi (car (last stops)))) (setq hi s)))
      (when (eq (car lo) (car hi))
        (setq hi (or (cadr (member lo stops)) lo)))
      (let* ((t0 (car lo)) (t1 (car hi))
             (u (if (= t0 t1) 0 (/ (- i t0) (max 1e-6 (- t1 t0)))))
             (u (* u u (- 3.0 (* 2.0 u))))
             (a (cdr lo)) (b (cdr hi))
             (r (round (+ (nth 0 a) (* u (- (nth 0 b) (nth 0 a))))))
             (g (round (+ (nth 1 a) (* u (- (nth 1 b) (nth 1 a))))))
             (bl (round (+ (nth 2 a) (* u (- (nth 2 b) (nth 2 a)))))))
        (format "#%02x%02x%02x" r g bl)))))

;; ---------------------------------------------------------------------
;; Rendering
;; ---------------------------------------------------------------------

(defun my/2048--center (s width)
  (let* ((s (or s "")) (len (string-width s))
         (pad (max 0 (- width len)))
         (left (/ pad 2)))
    (concat (make-string left ?\s) s (make-string (- pad left) ?\s))))

(defun my/2048--border-row (left mid right)
  (concat (char-to-string left)
          (string-join (make-list 4 (make-string my/2048--cell-w ?─))
                       (char-to-string mid))
          (char-to-string right)))

(defun my/2048--row-lines (row)
  "Return `my/2048--cell-h' strings rendering board ROW (a 4-vector)."
  (let* ((bar (propertize "│" 'face 'my/2048-border))
         (blank-cell (make-string my/2048--cell-w ?\s))
         (blank (concat bar (string-join (make-list 4 blank-cell) bar) bar))
         (cells (mapcar
                 (lambda (v)
                   (let ((txt (my/2048--center (if (zerop v) "" (number-to-string v))
                                                my/2048--cell-w)))
                     (if (zerop v)
                         (propertize txt 'face 'my/2048-empty)
                       (propertize txt 'face
                                   (list :foreground (my/2048--tile-color v)
                                         :weight 'bold)))))
                 (append row nil)))
         (numline (concat bar (string-join cells bar) bar))
         (pad-top (/ (1- my/2048--cell-h) 2))
         (pad-bot (- my/2048--cell-h 1 pad-top)))
    (append (make-list pad-top blank) (list numline) (make-list pad-bot blank))))

(defun my/2048--grid-lines ()
  (let (lines)
    (push (propertize (my/2048--border-row ?╭ ?┬ ?╮) 'face 'my/2048-border) lines)
    (dotimes (r 4)
      (dolist (l (my/2048--row-lines (aref my/2048--board r))) (push l lines))
      (push (propertize (my/2048--border-row (if (= r 3) ?╰ ?├)
                                              (if (= r 3) ?┴ ?┼)
                                              (if (= r 3) ?╯ ?┤))
                        'face 'my/2048-border)
            lines))
    (nreverse lines)))

(defun my/2048--apply-alignment (start end)
  (let ((prefix (propertize " " 'display '(space :align-to 2))))
    (put-text-property start end 'line-prefix prefix)
    (put-text-property start end 'wrap-prefix prefix)))

(defun my/2048-render ()
  (let ((buf (get-buffer-create my/2048-buffer-name)))
    (with-current-buffer buf
      (unless (derived-mode-p 'my/2048-mode) (my/2048-mode))
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert (propertize "2048" 'face 'my/2048-header) "\n\n")
        (insert (format "Score: %-8d Best: %d\n\n" my/2048--score my/2048--best))
        (dolist (l (my/2048--grid-lines)) (insert l "\n"))
        (insert "\n")
        (cond
         (my/2048--game-over
          (insert (propertize "  Game over — no more moves. Press n for a new game."
                              'face 'my/2048-game-over)
                  "\n\n"))
         (my/2048--won
          (insert (propertize "  You made 2048! Keep going, or press n for a new game."
                              'face 'my/2048-win)
                  "\n\n")))
        (insert (propertize "hjkl / arrows move   u undo   n new game   q quit"
                            'face 'my/2048-muted)
                "\n")
        (my/2048--apply-alignment (point-min) (point-max))
        (goto-char (point-min))))))

;; ---------------------------------------------------------------------
;; Commands
;; ---------------------------------------------------------------------

(defun my/2048--do-move (dir)
  (unless my/2048--game-over
    (let* ((res (my/2048--move my/2048--board dir))
           (new-board (car res)))
      (unless (equal new-board my/2048--board)
        (setq my/2048--undo (cons (my/2048--clone-board my/2048--board) my/2048--score))
        (setq my/2048--board (my/2048--spawn new-board))
        (setq my/2048--score (+ my/2048--score (cdr res)))
        (when (> my/2048--score my/2048--best)
          (setq my/2048--best my/2048--score)
          (my/2048--save-best))
        (unless my/2048--won
          (when (my/2048--has-2048-p my/2048--board) (setq my/2048--won t)))
        (unless (my/2048--moves-available-p my/2048--board)
          (setq my/2048--game-over t))))
    (my/2048-render)))

(defun my/2048-left () (interactive) (my/2048--do-move 'left))
(defun my/2048-right () (interactive) (my/2048--do-move 'right))
(defun my/2048-up () (interactive) (my/2048--do-move 'up))
(defun my/2048-down () (interactive) (my/2048--do-move 'down))

(defun my/2048-undo ()
  (interactive)
  (when my/2048--undo
    (setq my/2048--board (car my/2048--undo)
          my/2048--score (cdr my/2048--undo)
          my/2048--undo nil
          my/2048--game-over nil)
    (my/2048-render)))

(defun my/2048-new-game ()
  (interactive)
  (setq my/2048--board (my/2048--new-board)
        my/2048--score 0
        my/2048--game-over nil
        my/2048--won nil
        my/2048--undo nil)
  (my/2048-render))

(defun my/2048 ()
  "Open (or refocus) the 2048 buffer, starting a game if needed."
  (interactive)
  (unless my/2048--board
    (my/2048--load-best)
    (setq my/2048--board (my/2048--new-board)))
  (my/2048-render)
  (switch-to-buffer (get-buffer-create my/2048-buffer-name)))

(define-derived-mode my/2048-mode special-mode "2048"
  "Major mode for the native 2048 clone."
  (setq buffer-read-only t
        truncate-lines t
        cursor-type nil)
  (display-line-numbers-mode -1)
  (evil-define-key '(normal motion) my/2048-mode-map
    (kbd "h") #'my/2048-left
    (kbd "l") #'my/2048-right
    (kbd "k") #'my/2048-up
    (kbd "j") #'my/2048-down
    (kbd "<left>") #'my/2048-left
    (kbd "<right>") #'my/2048-right
    (kbd "<up>") #'my/2048-up
    (kbd "<down>") #'my/2048-down
    (kbd "u") #'my/2048-undo
    (kbd "n") #'my/2048-new-game
    (kbd "q") #'quit-window))

(evil-define-key 'normal 'global (kbd "<leader>a 2") #'my/2048)

(with-eval-after-load 'which-key
  (which-key-add-key-based-replacements
    "SPC a" "arcade"
    "SPC a 2" "2048"))

(provide 'init-2048)
;;; init-2048.el ends here
