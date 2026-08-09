;;; init-org-mathjax.el --- Fast LaTeX preview via a warm MathJax server -*- lexical-binding: t; -*-

;;; Commentary:
;; Swaps what actually renders org's inline LaTeX previews (org notes,
;; and the Tutor transcript -- both org-mode) from `latex' + `dvisvgm'
;; (measured: ~0.3s per fragment, fully synchronous, blocks Emacs solid)
;; to a persistent Node process running `mathjax-full' -- a pure-JS TeX
;; math engine, no LaTeX distribution involved at all. Measured warm:
;; 0.6ms-9.6ms per fragment against real constructs from
;; snippets/latex-mode/ (fractions, matrices, \operatorname*, \mathscr,
;; \mathbb/\mathfrak), all rendering correctly.
;;
;; Everything already working stays working: the inline-image-overlay
;; UX, org's own hash-based cache (content + org-format-latex-options,
;; including :scale -- see init-org.el), the DPI/font-relative scale fix.
;; Only the thing that actually produces the SVG changes, via `:around'
;; advice on `org-create-formula-image' -- not a core-code rewrite -- so
;; every caller (the cache-hit check, overlay placement) keeps working
;; unmodified, and any OTHER processing-type (manual `dvisvgm', org's
;; own unrelated *literal* `'mathjax' symbol used for HTML export --
;; confirmed by reading org.el, a different code path entirely that
;; never reaches this function) passes straight through untouched.

;;; Code:

(require 'org)
(require 'json)

(defconst my/org-mathjax-server-dir
  (expand-file-name "mathjax-server" user-emacs-directory)
  "Location of the Node render-server project (package.json + render-server.js).")

(defconst my/org-mathjax--proc-buffer-name " *org-mathjax-server*")

(defvar my/org-mathjax--process nil
  "The persistent render-server subprocess for this Emacs session, or nil.
One shared process, not buffer-local or per-fragment -- the whole point
is paying MathJax's module-load cost once instead of per fragment.")

(defvar my/org-mathjax--start-attempted nil
  "Non-nil once we've tried to warm the server up this session.")

;; ---------------------------------------------------------------------
;; Process lifecycle
;; ---------------------------------------------------------------------

(defun my/org-mathjax--sentinel (_proc _event)
  "Clear the process var on exit/crash so the next request transparently
respawns it instead of trying to talk to a dead process forever."
  (setq my/org-mathjax--process nil))

(defun my/org-mathjax--ensure-process ()
  "Return the live render-server process, starting it if needed.
Returns nil (rather than erroring) if it can't be started -- missing
`node' or the server script -- so callers can fall back cleanly."
  (if (process-live-p my/org-mathjax--process)
      my/org-mathjax--process
    (let ((script (expand-file-name "render-server.js" my/org-mathjax-server-dir)))
      (when (and (executable-find "node") (file-exists-p script))
        (let ((buf (get-buffer-create my/org-mathjax--proc-buffer-name)))
          (with-current-buffer buf
            (erase-buffer)
            (setq buffer-read-only nil))
          (setq my/org-mathjax--process
                (make-process
                 :name "org-mathjax-server"
                 :buffer buf
                 :command (list "node" script)
                 :connection-type 'pipe
                 :noquery t
                 :sentinel #'my/org-mathjax--sentinel)))))))

(defun my/org-mathjax--maybe-warm-up ()
  "Start the render server in the background the first time any org
buffer is visited this session, so it's already warm (module load +
init, ~150-200ms) well before a fragment actually needs rendering,
instead of paying that cost synchronously on the first preview.
`make-process' itself returns immediately -- the child's own startup
happens independently, not blocking this call."
  (unless my/org-mathjax--start-attempted
    (setq my/org-mathjax--start-attempted t)
    (my/org-mathjax--ensure-process)))

(add-hook 'org-mode-hook #'my/org-mathjax--maybe-warm-up)

;; ---------------------------------------------------------------------
;; Synchronous request/response
;; ---------------------------------------------------------------------
;; Stays synchronous from the caller's perspective -- matching
;; `org-create-formula-image''s own synchronous contract, so no async
;; rewrite of org's calling code is needed -- which is fine specifically
;; because a round trip is now single-digit milliseconds, not 300ms.

(defun my/org-mathjax--color-hex (color)
  "Convert COLOR (an Emacs color name or hex string) to a definite
#rrggbb, since an Emacs color name isn't guaranteed valid CSS/SVG
syntax. Returns nil (not a guessed fallback) if COLOR can't be
resolved, so the caller can fall back to the original renderer instead
of silently producing wrong-colored (possibly invisible) math."
  (cond
   ((not (stringp color)) nil)
   ((string-prefix-p "#" color) color)
   (t (let ((rgb (ignore-errors (color-name-to-rgb color))))
        (and rgb (apply #'color-rgb-to-hex (append rgb (list 2))))))))

(defconst my/org-mathjax--viewbox-units-per-em 1000.0
  "mathjax-full's internal SVG viewBox units per 1 em -- the standard
TeX/font-design convention, and confirmed directly from the library's
own source rather than assumed: `FontData.js' defines `x_height: .442'
(x-height is 0.442 em), and a lowercase \"x\" glyph measured 453
viewBox units, i.e. 453/1000 = .453 em -- matching .442 closely enough
(glyph-outline overshoot accounts for the gap) to confirm the 1000
constant. This -- 1 EM, not 1 EX/x-height -- is what a preview's
target size should be calibrated against, mirroring how the dvisvgm
path treats `frame-char-height' as equivalent to a full font size, not
a fraction of one.

An earlier version of this file used the measured x-height (453)
directly as the calibration reference instead of converting it to the
underlying em size -- effectively asking a fragment's x-height (well
under half an em) to fill a whole `frame-char-height' line, inflating
every preview by roughly 1/.442 =~ 2.3x (\"waaay larger [than the
text]\", reported 2026-08-01). Always calibrate against the em, not
against whatever glyph happened to be measured.")

(defun my/org-mathjax--px-per-viewbox-unit ()
  "Pixels-per-viewBox-unit so a reference 1em-tall span renders at
`my/org-latex-preview-char-ratio' * `frame-char-height' pixels,
further scaled by this buffer's own `text-scale-mode-amount' -- the
same target and the same zoom factor the dvisvgm path uses (see
`my/org-latex-preview-scale', init-org.el). Without the zoom factor,
Ctrl+scroll (`text-scale-adjust') resizes the surrounding text via
`face-remapping-alist' but not the math at all, since `frame-char-height'
measures the frame's font metrics and doesn't reflect a buffer-local
face remap -- previews would silently stop tracking zoom (reported
2026-08-01). Sent to the render server, which applies it uniformly to
whatever a fragment's own viewBox dimensions are, so taller constructs
(matrices, ...) still come out proportionally taller instead of every
fragment being forced to one flat size."
  (* (/ (* my/org-latex-preview-char-ratio (frame-char-height))
        my/org-mathjax--viewbox-units-per-em)
     (expt text-scale-mode-step text-scale-mode-amount)))

(defun my/org-mathjax--strip-delimiters (string)
  "Return (CONTENT . DISPLAY) for a raw org LaTeX fragment/environment
STRING -- org hands `org-create-formula-image' the fragment complete
with its own $.../$$...$$/\\(...\\)/\\[...\\] delimiters (or, for a
`latex-environment', the full \\begin{...}...\\end{...} text), but
MathJax's converter wants bare math content plus a display flag."
  (let ((s (string-trim string)))
    (cond
     ((string-prefix-p "$$" s) (cons (substring s 2 -2) t))
     ((string-prefix-p "$" s) (cons (substring s 1 -1) nil))
     ((string-prefix-p "\\[" s) (cons (substring s 2 -2) t))
     ((string-prefix-p "\\(" s) (cons (substring s 2 -2) nil))
     ((string-prefix-p "\\begin{" s) (cons s t))
     (t (cons s nil)))))

(defun my/org-mathjax--request (tex display fg bg scale)
  "Send one render request to the warm server, block briefly for the
reply. Returns the SVG string, or nil on any failure (no process,
timeout, bad JSON, or an explicit {\"error\":...} reply) -- nil always
means \"caller should fall back\", never a partial/best-effort result.

SCALE must be computed by the CALLER, in the org buffer, and passed in
-- not computed in here. `text-scale-mode-amount' (what
`my/org-mathjax--px-per-viewbox-unit' reads, via `frame-char-height'
too, though that one is frame- not buffer-scoped) is buffer-local;
computing it after the `with-current-buffer' switch below silently
reads the hidden server process buffer's own value (always 0, since
that buffer is never zoomed) instead of the real note's zoom level --
confirmed directly: previews rendered at a fixed size no matter how
zoomed the actual note was (reported 2026-08-01, even immediately
after the zoom-awareness fix that added the multiplier in the first
place -- the formula was right, it was just evaluated in the wrong
buffer)."
  (let ((proc (my/org-mathjax--ensure-process)))
    (when proc
      (with-current-buffer (process-buffer proc)
        (let ((start (point-max))
              (request (json-encode
                        `((id . 1)
                          (tex . ,tex)
                          (display . ,(if display t :json-false))
                          (fg . ,fg)
                          (bg . ,(or bg :json-false))
                          (scale . ,scale)))))
          (process-send-string proc (concat request "\n"))
          (let ((deadline (+ (float-time) 2.0)) ;; generous; warm round trips are ms-scale
                (found nil))
            (while (and (not found) (< (float-time) deadline))
              (accept-process-output proc 0.05)
              (goto-char start)
              (setq found (search-forward "\n" nil t)))
            (when found
              (let* ((line (buffer-substring-no-properties start (1- found)))
                     (resp (ignore-errors
                             (json-parse-string line :object-type 'alist
                                                :array-type 'list
                                                :null-object nil
                                                :false-object nil))))
                (and resp (not (alist-get 'error resp)) (alist-get 'svg resp))))))))))

;; ---------------------------------------------------------------------
;; org integration
;; ---------------------------------------------------------------------

;; Minimal entry: `org-format-latex' only needs `(assq processing-type
;; org-preview-latex-process-alist)' to be non-nil to reach the
;; "process to image" branch, and reads `:image-output-type' for the
;; cache filename extension -- the rest is unused since the advice
;; below intercepts before `org-create-formula-image''s original body
;; (the two-stage latex-compiler + image-converter pipeline) ever runs.
;; Named distinctly from org's own *literal* `'mathjax' processing-type
;; (a different, pre-existing branch in `org-format-latex' for HTML
;; export) to avoid silently colliding with it.
(with-eval-after-load 'org
  (add-to-list 'org-preview-latex-process-alist
               '(my-mathjax-svg :image-output-type "svg"))
  (setq org-preview-latex-default-process 'my-mathjax-svg))

(defun my/org-create-formula-image-mathjax (orig-fn string tofile options buffer &optional processing-type)
  "Fast path for `processing-type' `my-mathjax-svg': render via the
warm MathJax server instead of `orig-fn''s latex+dvisvgm pipeline.
Falls back to the real ORIG-FN (explicitly with `dvisvgm', the
known-good original type -- not a blind forward of PROCESSING-TYPE) on
any failure: server unavailable, unresolvable color, or a genuine
MathJax render error. A fragment MathJax can't handle still renders
correctly via the old pipeline instead of silently failing; this is
never worse than before, just not always as fast. Any other
PROCESSING-TYPE (the plain `dvisvgm' someone might still ask for by
hand, org's own unrelated `'mathjax' HTML-export symbol, ...) is a
complete no-op passthrough."
  (if (not (eq processing-type 'my-mathjax-svg))
      (funcall orig-fn string tofile options buffer processing-type)
    (let* ((fg (my/org-mathjax--color-hex (plist-get options :foreground)))
           (bg-raw (plist-get options :background))
           (bg (unless (equal bg-raw "Transparent")
                 (my/org-mathjax--color-hex bg-raw)))
           (bg-needed (and bg-raw (not (equal bg-raw "Transparent"))))
           (parsed (my/org-mathjax--strip-delimiters string))
           ;; Computed HERE, not inside `my/org-mathjax--request' -- this
           ;; function runs with `current-buffer' still the real org
           ;; note (org-format-latex never switches away from it), which
           ;; is what `text-scale-mode-amount' (buffer-local) needs to
           ;; correctly reflect this note's actual zoom level.
           (scale (my/org-mathjax--px-per-viewbox-unit))
           (svg (and fg (or bg (not bg-needed))
                     (my/org-mathjax--request (car parsed) (cdr parsed) fg bg scale))))
      (if svg
          (progn
            (with-temp-file tofile
              (insert svg))
            tofile)
        (funcall orig-fn string tofile options buffer 'dvisvgm)))))

(advice-add 'org-create-formula-image :around #'my/org-create-formula-image-mathjax)

(provide 'init-org-mathjax)
;;; init-org-mathjax.el ends here
