;;; init-debug.el --- Debugging: dape (Debug Adapter Protocol) -*- lexical-binding: t; -*-

;;; Commentary:
;; Real breakpoint/step debugging for every eglot-managed language in
;; this config -- Python via `debugpy', C/C++ and Rust via `gdb' (no
;; `codelldb' installed on this machine; rougher than lldb for Rust but
;; already on PATH). dape ships its own `dape-configs' defaults for
;; debugpy/gdb/codelldb -- not overridden here; `dape' prompts for a
;; config the first time it runs in a project.
;;
;; Bound on `eglot-mode-map', same shared-menu precedent as
;; init-prog.el's `<leader>l' menu, since debugging only applies in the
;; same eglot-managed buffers. Capitalized where they'd otherwise
;; collide with init-prog.el's existing `l r'/`l a'/`l f'/`l d' on that
;; same keymap.

;;; Code:

(require 'eglot)

(use-package dape
  :commands (dape dape-breakpoint-toggle))

(evil-define-key '(normal motion) eglot-mode-map
  (kbd "<leader>l B") #'dape-breakpoint-toggle
  (kbd "<leader>l D") #'dape
  (kbd "<leader>l c") #'dape-continue
  (kbd "<leader>l n") #'dape-next
  (kbd "<leader>l i") #'dape-step-in
  (kbd "<leader>l o") #'dape-step-out
  (kbd "<leader>l q") #'dape-quit)

(provide 'init-debug)
;;; init-debug.el ends here
