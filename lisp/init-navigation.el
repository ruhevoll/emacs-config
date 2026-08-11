;;; init-navigation.el --- Minibuffer completion, hover docs -*- lexical-binding: t; -*-

;;; Commentary:
;; Vertico is corfu's minibuffer-side counterpart -- same idea (vertical
;; candidate list, no separate completion buffer), same ecosystem
;; (orderless for out-of-order fuzzy matching, marginalia for
;; annotations, consult for the actual jump-to-X commands). This is what
;; `M-x', buffer switching, `imenu', and project-wide search all ride on
;; top of; without it they fall back to stock single-line completion.
;;
;; `embark-consult' just teaches the `embark' already in
;; init-completion.el how to act on consult's own candidate lists
;; (e.g. export a `consult-ripgrep' result set to a grep buffer).
;;
;; `eldoc-box' is scoped to `eglot-managed-mode' specifically, not
;; turned on globally -- it's the fix for eglot's hover/signature help
;; getting squeezed into a one-line echo area; outside of eglot buffers
;; the default echo-area eldoc is fine.

;;; Code:

(use-package vertico
  :init (vertico-mode))

(use-package orderless
  :custom
  (completion-styles '(orderless basic))
  (completion-category-overrides '((file (styles basic partial-completion)))))

(use-package marginalia
  :init (marginalia-mode))

(use-package consult
  :bind (([remap switch-to-buffer] . consult-buffer)
         ([remap goto-line] . consult-goto-line)
         ([remap yank-pop] . consult-yank-pop)
         ([remap imenu] . consult-imenu)))

(use-package embark-consult
  :after (embark consult)
  :hook (embark-collect-mode . consult-preview-at-point-mode))

(use-package eldoc-box
  :hook (eglot-managed-mode . eldoc-box-hover-mode)
  :custom
  (eldoc-box-only-multi-line t))

(provide 'init-navigation)
;;; init-navigation.el ends here
