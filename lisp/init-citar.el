;;; init-citar.el --- Bibliography management via citar -*- lexical-binding: t; -*-
;;; Code:

(use-package citar
  :custom
  (citar-bibliography '("~/Org/bibliography.bib"))
  :bind (("C-c b b" . citar-insert-citation)
         ("C-c b o" . citar-open)))

(use-package citar-embark
  :after (citar embark)
  :config
  (citar-embark-mode))

(use-package citar-org-roam
  :after (citar org-roam)
  :config
  (citar-org-roam-mode))

(provide 'init-citar)
;;; init-citar.el ends here
