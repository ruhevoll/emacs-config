;;; init-agenda.el --- Agenda, task grouping, and a visual calendar -*- lexical-binding: t; -*-
;;; Code:

(use-package org-super-agenda
  :after org
  :custom
  (org-super-agenda-groups
   '((:name "Overdue" :deadline past :scheduled past :face error)
     (:name "Today" :time-grid t :scheduled today :deadline today)
     (:name "Next" :todo "NEXT")
     (:name "Waiting" :todo "WAITING")
     (:name "Upcoming" :deadline future :scheduled future)
     (:name "To Do" :todo "TODO")))
  :config
  (org-super-agenda-mode))

(setq org-agenda-custom-commands
      '(("d" "Daily overview" agenda ""
         ((org-agenda-span 'day)))
        ("w" "Weekly review" agenda ""
         ((org-agenda-span 'week)))))

;; The calendar itself lives in init-calendar.el -- a custom week-view
;; time grid (Teams/Outlook-style colored blocks), not calfw's plain
;; month-grid day-cell list. See that file for why.

(evil-define-key 'normal 'global
  (kbd "<leader>o a") #'org-agenda)

(provide 'init-agenda)
;;; init-agenda.el ends here
