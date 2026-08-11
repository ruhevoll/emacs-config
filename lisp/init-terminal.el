;;; init-terminal.el --- vterm: a real terminal inside Emacs -*- lexical-binding: t; -*-

;;; Commentary:
;; For cargo/pip/make/git workflows that just need a real shell rather
;; than any of the Elisp-side wrappers already in this config. Opens in
;; the current project's root when projectile knows one, matching the
;; venv/compile-commands project-root awareness elsewhere
;; (init-python.el, init-cpp.el). Added to `popper-reference-buffers'
;; (init-workspace.el) so it's a toggleable panel, not a buffer that
;; permanently occupies a window split.
;;
;; Bound at `SPC o t' (init-keys.el) -- fits the existing "`SPC o' opens
;; a panel/desk" idiom used by agenda/calendar/weather/radar/mail/news/
;; notes/dev-desk, rather than inventing a new prefix.
;;
;; `my/agent-open' is the same idea aimed at an actual coding agent
;; (`claude' or `codex', both already on PATH) rather than a plain
;; shell -- a project-rooted vterm with `vterm-shell' pointed straight
;; at the CLI instead of $SHELL, so it starts the agent directly
;; instead of a shell you'd then have to launch it from. This is
;; deliberately just a terminal, not a bespoke chat buffer: the agent
;; CLI already is the UI. Backend toggle mirrors Tars's
;; `my/tutor-toggle-backend' (init-tutor.el) -- same Grok/Claude-style
;; single active-backend variable, same pattern, different prefix since
;; this shares `SPC o' with every other desk instead of owning `SPC a'.

;;; Code:

(use-package vterm
  :commands vterm)

(defun my/vterm-project ()
  "Open (or switch to) a vterm in the current project's root."
  (interactive)
  (let ((default-directory (or (and (fboundp 'projectile-project-root) (projectile-project-root))
                                default-directory)))
    (vterm)))

(defcustom my/agent-backend 'claude
  "Active coding-agent backend for `my/agent-open': `claude' or `codex'."
  :type '(choice (const claude) (const codex)))

(defcustom my/agent-claude-command "claude"
  "Command used to launch the Claude coding agent CLI.")

(defcustom my/agent-codex-command "codex"
  "Command used to launch the Codex coding agent CLI.")

(defun my/agent-toggle-backend ()
  "Toggle `my/agent-open' between the Claude and Codex CLIs."
  (interactive)
  (setq my/agent-backend (if (eq my/agent-backend 'claude) 'codex 'claude))
  (message "Coding agent backend: %s" my/agent-backend))

(defun my/agent-open ()
  "Open (or switch to) a project-rooted terminal running the active
coding agent CLI (`claude' or `codex', per `my/agent-backend',
toggled with `SPC o B') -- a full agent session (multi-file edits,
tool use), not a chat panel. One buffer per project+backend, so
switching projects or toggling backend doesn't stomp on a
still-running session."
  (interactive)
  (let* ((root (or (and (fboundp 'projectile-project-root) (projectile-project-root))
                    default-directory))
         (default-directory root)
         (vterm-shell (pcase my/agent-backend
                        ('claude my/agent-claude-command)
                        ('codex my/agent-codex-command)
                        (backend (user-error "Unknown agent backend %S" backend))))
         (buffer-name (format "*agent:%s:%s*"
                               my/agent-backend
                               (file-name-nondirectory (directory-file-name root)))))
    (vterm buffer-name)))

(provide 'init-terminal)
;;; init-terminal.el ends here
