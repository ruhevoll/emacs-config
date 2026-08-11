;;; anthropic-dark-theme.el --- Warm charcoal theme with a terracotta accent -*- lexical-binding: t; -*-

;;; Commentary:
;; A hand-built theme inspired by Anthropic/Claude's dark-mode palette:
;; warm charcoal backgrounds, soft off-white text, and a terracotta-orange
;; accent used sparingly for keywords, links, and UI highlights. The exact
;; hex values are an approximation typed from memory of the public brand,
;; not pulled from an official palette file -- tune the `let*' bindings
;; below to taste.

;;; Code:

(deftheme anthropic-dark
  "Warm charcoal dark theme with a terracotta accent, in the style of Anthropic/Claude.")

(let* ((bg          "#262624")
       (bg-alt      "#30302E")
       (bg-highlight "#3A3A38")
       (bg-selection "#4A4A46")
       (fg          "#FAFAF7")
       (fg-dim      "#C2C0B6")
       (fg-faint    "#8A8778")
       (accent      "#D97757")
       (accent-soft "#E0A080")
       (red         "#C4635A")
       (green       "#7B9E77")
       (blue        "#6A9BC3")
       (yellow      "#D4A857")
       (purple      "#A697C4")
       (cursor      accent)
       (border      "#3F3F3B"))

  (custom-theme-set-faces
   'anthropic-dark

   ;; --- Core ---
   `(default ((t (:background ,bg :foreground ,fg))))
   `(cursor ((t (:background ,cursor))))
   `(fringe ((t (:background ,bg))))
   `(region ((t (:background ,bg-selection))))
   `(highlight ((t (:background ,bg-highlight))))
   `(hl-line ((t (:background ,bg-alt))))
   `(shadow ((t (:foreground ,fg-faint))))
   `(secondary-selection ((t (:background ,bg-highlight))))
   `(vertical-border ((t (:foreground ,border))))
   `(window-divider ((t (:foreground ,border))))
   `(minibuffer-prompt ((t (:foreground ,accent :weight bold))))
   `(link ((t (:foreground ,accent :underline t))))
   `(link-visited ((t (:foreground ,purple :underline t))))
   `(tooltip ((t (:background ,bg-alt :foreground ,fg))))
   `(error ((t (:foreground ,red :weight bold))))
   `(warning ((t (:foreground ,yellow :weight bold))))
   `(success ((t (:foreground ,green :weight bold))))

   ;; --- Line numbers ---
   `(line-number ((t (:foreground ,fg-faint :background ,bg))))
   `(line-number-current-line ((t (:foreground ,accent :background ,bg :weight bold))))

   ;; --- Search / paren ---
   `(isearch ((t (:background ,accent :foreground ,bg))))
   `(lazy-highlight ((t (:background ,bg-highlight :foreground ,accent-soft))))
   `(show-paren-match ((t (:background ,accent :foreground ,bg :weight bold))))
   `(show-paren-mismatch ((t (:background ,red :foreground ,bg :weight bold))))

   ;; --- Mode line ---
   `(mode-line ((t (:background ,bg-alt :foreground ,fg :box (:line-width 1 :color ,border)))))
   `(mode-line-inactive ((t (:background ,bg :foreground ,fg-faint :box (:line-width 1 :color ,border)))))
   `(mode-line-buffer-id ((t (:foreground ,accent :weight bold))))
   `(doom-modeline-bar ((t (:background ,accent))))
   `(doom-modeline-buffer-file ((t (:foreground ,fg :weight bold))))
   `(doom-modeline-buffer-modified ((t (:foreground ,yellow))))
   `(doom-modeline-project-dir ((t (:foreground ,accent :weight bold))))

   ;; --- Font lock ---
   `(font-lock-comment-face ((t (:foreground ,fg-faint :slant italic))))
   `(font-lock-doc-face ((t (:foreground ,fg-faint :slant italic))))
   `(font-lock-string-face ((t (:foreground ,green))))
   `(font-lock-keyword-face ((t (:foreground ,accent :weight bold))))
   `(font-lock-function-name-face ((t (:foreground ,blue :weight bold))))
   `(font-lock-variable-name-face ((t (:foreground ,fg))))
   `(font-lock-constant-face ((t (:foreground ,purple))))
   `(font-lock-type-face ((t (:foreground ,yellow))))
   `(font-lock-builtin-face ((t (:foreground ,accent-soft))))
   `(font-lock-preprocessor-face ((t (:foreground ,accent))))
   `(font-lock-negation-char-face ((t (:foreground ,red))))
   `(font-lock-warning-face ((t (:foreground ,yellow :weight bold))))

   ;; --- Org mode ---
   `(org-document-title ((t (:foreground ,accent :weight bold :height 1.3))))
   `(org-document-info ((t (:foreground ,fg-dim))))
   `(org-level-1 ((t (:foreground ,accent :weight bold :height 1.15))))
   `(org-level-2 ((t (:foreground ,blue :weight bold :height 1.08))))
   `(org-level-3 ((t (:foreground ,green :weight bold))))
   `(org-level-4 ((t (:foreground ,yellow :weight bold))))
   `(org-level-5 ((t (:foreground ,purple :weight bold))))
   `(org-level-6 ((t (:foreground ,accent-soft :weight bold))))
   `(org-level-7 ((t (:foreground ,fg-dim :weight bold))))
   `(org-level-8 ((t (:foreground ,fg-faint :weight bold))))
   `(org-todo ((t (:foreground ,red :weight bold))))
   `(org-todo-waiting ((t (:foreground ,yellow :weight bold))))
   `(org-todo-next ((t (:foreground ,blue :weight bold :underline t))))
   `(org-done ((t (:foreground ,green :weight bold))))
   `(org-headline-done ((t (:foreground ,fg-faint :strike-through t))))
   `(org-date ((t (:foreground ,blue :underline t))))
   `(org-tag ((t (:foreground ,fg-faint :weight normal))))
   `(org-link ((t (:foreground ,accent :underline t))))
   `(org-code ((t (:foreground ,accent-soft :background ,bg-alt))))
   `(org-verbatim ((t (:foreground ,green :background ,bg-alt))))
   `(org-block ((t (:background ,bg-alt :extend t))))
   `(org-block-begin-line ((t (:foreground ,fg-faint :background ,bg-alt :extend t))))
   `(org-block-end-line ((t (:foreground ,fg-faint :background ,bg-alt :extend t))))
   `(org-quote ((t (:background ,bg-alt :slant italic :extend t))))
   `(org-table ((t (:foreground ,blue))))
   `(org-meta-line ((t (:foreground ,fg-faint))))
   `(org-special-keyword ((t (:foreground ,fg-faint))))
   `(org-drawer ((t (:foreground ,fg-faint))))
   `(org-property-value ((t (:foreground ,fg-dim))))
   `(org-checkbox ((t (:foreground ,accent :weight bold))))
   `(org-ellipsis ((t (:foreground ,accent :weight bold :underline nil))))
   `(org-formula ((t (:foreground ,purple))))
   `(org-latex-and-related ((t (:foreground ,blue))))

   ;; --- org-modern ---
   `(org-modern-symbol ((t (:foreground ,accent))))
   `(org-modern-tag ((t (:foreground ,bg :background ,fg-faint :weight bold :box nil))))
   `(org-modern-date-active ((t (:foreground ,bg :background ,blue :weight bold))))
   `(org-modern-date-inactive ((t (:foreground ,fg :background ,bg-alt))))
   `(org-modern-todo ((t (:foreground ,bg :background ,red :weight bold))))
   `(org-modern-done ((t (:foreground ,bg :background ,green :weight bold))))
   `(org-modern-block-name ((t (:foreground ,fg-faint :background ,bg-alt))))
   `(org-modern-label ((t (:box (:line-width 1 :color ,border)))))

   ;; --- org-agenda ---
   `(org-agenda-structure ((t (:foreground ,accent :weight bold))))
   `(org-agenda-date ((t (:foreground ,blue :weight bold))))
   `(org-agenda-date-today ((t (:foreground ,accent :weight bold :underline t))))
   `(org-agenda-date-weekend ((t (:foreground ,fg-dim))))
   `(org-scheduled ((t (:foreground ,fg-dim))))
   `(org-scheduled-today ((t (:foreground ,fg :weight bold))))
   `(org-scheduled-previously ((t (:foreground ,red))))
   `(org-upcoming-deadline ((t (:foreground ,yellow :weight bold))))
   `(org-warning ((t (:foreground ,red :weight bold))))
   `(org-super-agenda-header ((t (:foreground ,accent :weight bold :height 1.05))))

   ;; --- Completion (corfu) ---
   `(corfu-default ((t (:background ,bg-alt :foreground ,fg))))
   `(corfu-current ((t (:background ,bg-highlight :foreground ,accent :weight bold))))
   `(corfu-border ((t (:background ,border))))
   `(corfu-bar ((t (:background ,accent))))

   ;; --- which-key ---
   `(which-key-key-face ((t (:foreground ,accent :weight bold))))
   `(which-key-group-description-face ((t (:foreground ,blue))))
   `(which-key-command-description-face ((t (:foreground ,fg))))
   `(which-key-local-map-description-face ((t (:foreground ,purple))))

   ;; --- Magit ---
   `(magit-branch-local ((t (:foreground ,blue :weight bold))))
   `(magit-branch-remote ((t (:foreground ,green :weight bold))))
   `(magit-diff-added ((t (:foreground ,green))))
   `(magit-diff-removed ((t (:foreground ,red))))
   `(magit-diff-added-highlight ((t (:foreground ,green :background ,bg-highlight))))
   `(magit-diff-removed-highlight ((t (:foreground ,red :background ,bg-highlight))))
   `(magit-section-heading ((t (:foreground ,accent :weight bold))))
   `(magit-hash ((t (:foreground ,fg-faint))))

   ;; --- Dashboard ---
   `(dashboard-text-banner ((t (:foreground ,accent-soft :weight light))))
   `(dashboard-banner-logo-title ((t (:foreground ,accent :weight bold :height 1.15))))
   `(dashboard-navigator ((t (:foreground ,accent :weight bold))))
   `(dashboard-heading ((t (:foreground ,blue :weight bold))))
   `(dashboard-items-face ((t (:foreground ,fg))))
   `(dashboard-no-items-face ((t (:foreground ,fg-faint))))
   `(dashboard-footer-face ((t (:foreground ,fg-faint :slant italic))))
   `(dashboard-footer-icon-face ((t (:foreground ,accent))))
   `(dashboard-pill ((t (:foreground ,bg :background ,accent))))
   `(dashboard-card-border ((t (:foreground ,border))))

   ;; --- week-view calendar ---
   `(my/cal-block-todo ((t (:foreground ,bg :background ,red :weight bold))))
   `(my/cal-block-next ((t (:foreground ,bg :background ,blue :weight bold))))
   `(my/cal-block-waiting ((t (:foreground ,bg :background ,yellow :weight bold))))
   `(my/cal-block-done ((t (:foreground ,bg :background ,green :weight bold))))
   `(my/cal-grid-line ((t (:foreground ,border))))
   `(my/cal-today-border ((t (:foreground ,accent :weight bold))))
   `(my/cal-today-column ((t (:background ,bg-alt))))
   `(my/cal-now-marker ((t (:foreground ,accent :weight bold))))
   `(my/cal-header ((t (:foreground ,fg-dim :weight bold))))

   ;; --- Weather ---
   `(my/wx-header ((t (:foreground ,accent :weight bold :height 1.15))))
   `(my/wx-muted ((t (:foreground ,fg-faint))))
   `(my/wx-card-border ((t (:foreground ,border))))
   `(my/wx-day-name ((t (:foreground ,fg-dim :weight bold))))
   `(my/wx-day-selected ((t (:foreground ,accent :weight bold))))
   `(my/wx-temp-high ((t (:foreground ,fg :weight bold))))
   `(my/wx-temp-low ((t (:foreground ,fg-faint))))
   `(my/wx-series-temp ((t (:foreground ,accent :weight bold))))
   `(my/wx-series-humidity ((t (:foreground ,blue))))
   `(my/wx-series-wind ((t (:foreground ,fg-dim))))
   `(my/wx-series-precip ((t (:foreground ,blue :weight bold))))
   `(my/wx-series-snow ((t (:foreground ,fg))))
   `(my/wx-series-ice ((t (:foreground ,purple))))
   `(my/wx-section ((t (:foreground ,accent :weight bold))))
   `(my/wx-pop-warn ((t (:foreground ,yellow :weight bold))))
   `(my/wx-metric ((t (:foreground ,fg-dim))))
   `(my/wx-hero ((t (:foreground ,fg :weight bold :height 1.05))))
   `(my/wx-rule ((t (:foreground ,border))))
   `(my/wx-icon-clear ((t (:foreground ,accent :weight normal))))
   `(my/wx-icon-partly ((t (:foreground ,blue :weight normal))))
   `(my/wx-icon-cloudy ((t (:foreground ,fg-faint :weight normal))))
   `(my/wx-icon-rain ((t (:foreground ,blue :weight bold))))
   `(my/wx-icon-storm ((t (:foreground ,yellow :weight bold))))
   `(my/wx-icon-snow ((t (:foreground ,fg :weight normal))))
   `(my/wx-icon-fog ((t (:foreground ,fg-faint :slant italic))))
   `(my/wx-icon-wind ((t (:foreground ,fg-dim))))

   ;; --- Radar desk ---
   `(my/radar-header ((t (:foreground ,accent :weight bold :height 1.15))))
   `(my/radar-muted ((t (:foreground ,fg-faint))))
   `(my/radar-section ((t (:foreground ,accent :weight bold))))
   `(my/radar-map-frame ((t (:foreground ,border))))
   `(my/radar-map-water ((t (:foreground ,bg-highlight))))
   `(my/radar-map-land ((t (:foreground ,fg-faint))))
   `(my/radar-map-border ((t (:foreground ,accent :weight bold))))
   `(my/radar-map-marker ((t (:foreground ,fg-dim :weight bold))))
   `(my/radar-sev-extreme ((t (:foreground ,red :weight bold))))
   `(my/radar-sev-severe ((t (:foreground ,yellow :weight bold))))
   `(my/radar-sev-moderate ((t (:foreground ,accent :weight bold))))
   `(my/radar-sev-minor ((t (:foreground ,fg-faint))))
   `(my/radar-sig ((t (:foreground ,blue))))
   `(my/radar-mode-on ((t (:foreground ,accent :weight bold))))
   `(my/radar-mode-off ((t (:foreground ,fg-faint))))
   `(my/radar-selected ((t (:background ,bg-highlight :foreground ,fg))))

   ;; --- Minibuffer completion (vertico/orderless/marginalia) ---
   `(vertico-current ((t (:background ,bg-highlight :foreground ,accent :weight bold))))
   `(orderless-match-face-0 ((t (:foreground ,accent :weight bold))))
   `(orderless-match-face-1 ((t (:foreground ,blue :weight bold))))
   `(orderless-match-face-2 ((t (:foreground ,green :weight bold))))
   `(orderless-match-face-3 ((t (:foreground ,purple :weight bold))))
   `(marginalia-documentation ((t (:foreground ,fg-faint :slant italic))))
   `(marginalia-key ((t (:foreground ,accent))))

   ;; --- eldoc-box hover ---
   `(eldoc-box-border ((t (:background ,border))))
   `(eldoc-box-body ((t (:background ,bg-alt :foreground ,fg))))

   ;; --- diff-hl gutter ---
   `(diff-hl-insert ((t (:foreground ,green :background ,green))))
   `(diff-hl-change ((t (:foreground ,blue :background ,blue))))
   `(diff-hl-delete ((t (:foreground ,red :background ,red))))

   ;; --- blamer inline blame ---
   `(blamer-face ((t (:foreground ,fg-faint :slant italic :height 0.9))))

   ;; --- treemacs ---
   `(treemacs-root-face ((t (:foreground ,accent :weight bold :height 1.1))))
   `(treemacs-git-modified-face ((t (:foreground ,yellow))))
   `(treemacs-git-added-face ((t (:foreground ,green))))
   `(treemacs-git-renamed-face ((t (:foreground ,blue))))
   `(treemacs-git-untracked-face ((t (:foreground ,fg-faint :slant italic))))
   `(treemacs-git-ignored-face ((t (:foreground ,fg-faint))))
   `(treemacs-git-conflict-face ((t (:foreground ,red :weight bold))))

   ;; --- rainbow-delimiters (dim rotation, not full-saturation rainbow --
   ;; "terracotta accent sparingly" per HANDOFF.md) ---
   `(rainbow-delimiters-depth-1-face ((t (:foreground ,fg-dim))))
   `(rainbow-delimiters-depth-2-face ((t (:foreground ,blue))))
   `(rainbow-delimiters-depth-3-face ((t (:foreground ,green))))
   `(rainbow-delimiters-depth-4-face ((t (:foreground ,purple))))
   `(rainbow-delimiters-depth-5-face ((t (:foreground ,yellow))))
   `(rainbow-delimiters-depth-6-face ((t (:foreground ,accent-soft))))
   `(rainbow-delimiters-depth-7-face ((t (:foreground ,fg-faint))))
   `(rainbow-delimiters-depth-8-face ((t (:foreground ,blue))))
   `(rainbow-delimiters-depth-9-face ((t (:foreground ,green))))
   `(rainbow-delimiters-unmatched-face ((t (:foreground ,red :weight bold)))))

  (custom-theme-set-variables
   'anthropic-dark
   `(evil-normal-state-cursor '(,cursor box))
   `(evil-insert-state-cursor '(,accent-soft bar))
   `(evil-visual-state-cursor '(,purple box))
   `(evil-replace-state-cursor '(,red box))
   `(evil-operator-state-cursor '(,yellow hollow))))

(provide-theme 'anthropic-dark)

;;; anthropic-dark-theme.el ends here
