;;; init-org-roam.el --- Org-roam note graph -*- lexical-binding: t; -*-
;;; Code:

(use-package org-roam
  :after org
  :init
  (setq org-roam-v2-ack t)
  :custom
  (org-roam-directory (file-truename "~/Org/roam"))
  :bind (("C-c n l" . org-roam-buffer-toggle)
         ("C-c n f" . org-roam-node-find)
         ("C-c n g" . org-roam-graph)
         ("C-c n i" . org-roam-node-insert)
         ("C-c n c" . my/notes-new-note)
         ("C-c n d n" . org-roam-dailies-capture-today))
  :config
  (org-roam-db-autosync-mode)

  ;; The old per-subject entries here (Convex Analysis/Machine
  ;; Learning/Probability Theory, each with its folder+tags hardcoded)
  ;; are superseded by `my/notes-new-note' (init-notes-desk.el, bound
  ;; above to the same "C-c n c" this used to run) -- it prompts for any
  ;; subject, existing or brand new, instead of needing a new template
  ;; entry hand-written here every time a subject is added. Kept "d" since
  ;; org-roam's other entry points (e.g. `org-roam-node-insert' creating a
  ;; new node) still expect at least one template to exist.
  (setq org-roam-capture-templates
        '(("d" "default" plain "%?"
           :target (file+head "%<%Y%m%d%H%M%S>-${slug}.org"
                              "#+title: ${title}\n")
           :unnarrowed t))))

(provide 'init-org-roam)
;;; init-org-roam.el ends here
