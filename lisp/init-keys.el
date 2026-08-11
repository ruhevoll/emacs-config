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

  ;; Git/GitHub (init-git.el) -- global, not mode-local: git operates on
  ;; the current buffer/repo regardless of major mode.
  (kbd "<leader>g g") #'magit-status
  (kbd "<leader>g n") #'diff-hl-next-hunk
  (kbd "<leader>g p") #'diff-hl-previous-hunk
  (kbd "<leader>g s") #'diff-hl-stage-current-hunk
  (kbd "<leader>g u") #'diff-hl-revert-hunk
  (kbd "<leader>g b") #'blamer-mode
  (kbd "<leader>g o") #'browse-at-remote
  (kbd "<leader>g f") #'forge-dispatch

  ;; Project (init-projects.el / init-workspace.el)
  (kbd "<leader>p f") #'projectile-find-file
  (kbd "<leader>p s") #'consult-ripgrep
  (kbd "<leader>p b") #'consult-project-buffer
  (kbd "<leader>p p") #'projectile-switch-project
  (kbd "<leader>p k") #'projectile-kill-buffers
  (kbd "<leader>p t") #'treemacs

  ;; Buffer (init-navigation.el / init-workspace.el)
  (kbd "<leader>b b") #'consult-buffer
  (kbd "<leader>b k") #'kill-current-buffer
  (kbd "<leader>b i") #'consult-imenu
  (kbd "<leader>b o") #'imenu-list-smart-toggle

  ;; Workspace/panel (init-workspace.el)
  (kbd "<leader>w w") #'persp-switch
  (kbd "<leader>w n") #'persp-next
  (kbd "<leader>w p") #'persp-prev
  (kbd "<leader>w k") #'persp-kill
  (kbd "<leader>w t") #'popper-toggle-latest
  (kbd "<leader>w c") #'popper-cycle

  ;; Terminal (init-terminal.el) -- fits the existing "SPC o opens a
  ;; panel/desk" idiom used by agenda/calendar/weather/radar/etc.
  (kbd "<leader>o t") #'my/vterm-project
  (kbd "<leader>o A") #'my/agent-open
  (kbd "<leader>o B") #'my/agent-toggle-backend
  (kbd "<leader>o l") #'my/learning-open)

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
    "SPC g n" "next hunk"
    "SPC g p" "previous hunk"
    "SPC g s" "stage hunk"
    "SPC g u" "revert hunk"
    "SPC g b" "toggle inline blame"
    "SPC g o" "open at remote (browser)"
    "SPC g f" "forge (PRs/issues)"
    "SPC p" "project"
    "SPC p f" "find file"
    "SPC p s" "search (ripgrep)"
    "SPC p b" "switch buffer (project)"
    "SPC p p" "switch project"
    "SPC p k" "kill project buffers"
    "SPC p t" "file tree"
    "SPC b" "buffer"
    "SPC b b" "switch buffer"
    "SPC b k" "kill buffer"
    "SPC b i" "jump to symbol (imenu)"
    "SPC b o" "outline sidebar"
    "SPC w" "workspace/panel"
    "SPC w w" "switch/create workspace"
    "SPC w n" "next workspace"
    "SPC w p" "previous workspace"
    "SPC w k" "kill workspace"
    "SPC w t" "toggle panel"
    "SPC w c" "cycle panels"
    "SPC l" "language tooling"
    "SPC l r" "rename symbol"
    "SPC l a" "code actions"
    "SPC l f" "format buffer"
    "SPC l d" "docs (eldoc)"
    "SPC l B" "toggle breakpoint"
    "SPC l D" "start debugger"
    "SPC l n" "step over"
    "SPC l i" "step in"
    "SPC l o" "step out"
    "SPC l q" "quit debugger"
    "SPC l G" "gdb-mi (disassembly/registers/memory)"
    "SPC o" "org/agenda"
    "SPC o a" "agenda"
    "SPC o c" "calendar"
    "SPC o w" "weather"
    "SPC o r" "radar desk"
    "SPC o m" "mail desk"
    "SPC o n" "news desk"
    "SPC o s" "tars"
    "SPC o o" "notes desk"
    "SPC o t" "terminal (vterm)"
    "SPC o A" "coding agent (claude/codex)"
    "SPC o B" "toggle agent backend"
    "SPC o l" "learning desk"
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
