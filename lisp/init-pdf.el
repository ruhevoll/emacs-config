;;; init-pdf.el --- PDF viewing -*- lexical-binding: t; -*-
;;; Code:

(use-package pdf-tools
  :hook (pdf-view-mode . (lambda () (display-line-numbers-mode -1)))
  :config
  (pdf-tools-install)
  (setq-default pdf-view-display-size 'fit-page)
  (setq pdf-view-use-scaling t)
  (setq pdf-view-use-imagemagick nil))

(provide 'init-pdf)
;;; init-pdf.el ends here
