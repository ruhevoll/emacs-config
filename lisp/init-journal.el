;;; init-journal.el --- Daily journal entries -*- lexical-binding: t; -*-
;;; Code:

(use-package org-journal
  :custom
  (org-journal-dir "~/Org/journal")
  (org-journal-file-format "%Y%m%d.org")
  :bind ("C-c n j" . org-journal-new-entry))

(provide 'init-journal)
;;; init-journal.el ends here
