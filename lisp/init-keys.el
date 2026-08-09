;;; init-keys.el --- Global keybindings and leader-key discoverability -*- lexical-binding: t; -*-
;;; Code:

(use-package which-key
  :init (which-key-mode)
  :custom
  (which-key-idle-delay 0.4)
  (which-key-add-column-padding 2))

(evil-define-key 'normal 'global
  (kbd "<leader>d") #'my/dash-open
  (kbd "<leader>c") #'org-capture
  (kbd "<leader>t t") #'my/toggle-anthropic-theme
  (kbd "<leader>t l") #'load-theme
  (kbd "<leader>g g") #'magit-status)

(global-set-key (kbd "C-c c") 'org-capture)

;; Label the leader-key groups so which-key's popup reads as a menu
;; instead of a flat list of raw commands.
(with-eval-after-load 'which-key
  (which-key-add-key-based-replacements
    "SPC d" "dashboard"
    "SPC c" "capture"
    "SPC t" "theme"
    "SPC t t" "toggle dark/light"
    "SPC t l" "load theme (picker)"
    "SPC g" "git"
    "SPC g g" "magit status"
    "SPC o" "org/agenda"
    "SPC o a" "agenda"
    "SPC o c" "calendar"
    "SPC o w" "weather"
    "SPC o r" "radar desk"
    "SPC o m" "mail desk"
    "SPC o n" "news desk"
    "SPC o s" "tars"
    "SPC o o" "notes desk"
    "SPC a" "tutor (study)"
    "SPC a o" "open tutor"
    "SPC a a" "ask about this (your words)"
    "SPC a f" "follow-up"
    "SPC a b" "toggle Grok/Claude"
    "SPC a i" "insert last answer"
    "SPC a k" "clear history"
    "SPC z" "latex preview zoom"
    "SPC z +" "zoom in"
    "SPC z -" "zoom out"
    "SPC z 0" "zoom reset"
    "C-c n" "notes (org-roam)"
    "C-c n j" "journal: new entry"
    "C-c n t" "browse topics"
    "C-c n n" "next note (sibling)"
    "C-c n p" "previous note (sibling)"
    "C-c n u" "up to topics browser"
    "C-c b" "bibliography (citar)"))

(provide 'init-keys)
;;; init-keys.el ends here
