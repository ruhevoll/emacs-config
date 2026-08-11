;;; init-rust.el --- Rust editing: formatting, cargo -*- lexical-binding: t; -*-

;;; Commentary:
;; eglot + corfu already give Rust full LSP completion via
;; `rust-analyzer' (init-completion.el, `rust-ts-mode' hooked there) --
;; this module is `rustfmt' on save (same subprocess +
;; `replace-buffer-contents' approach as `my/cpp-format-buffer') plus
;; cargo build/test/run wired into the `<leader>l' menu, mirroring
;; `init-cpp.el''s structure. No external major-mode package needed --
;; `rust-ts-mode' is built into Emacs 30.

;;; Code:

;; `rust-ts-mode-map' isn't bound until `rust-ts-mode' is actually
;; loaded -- same reasoning as the `c-ts-mode' require in init-cpp.el.
(require 'rust-ts-mode)

(defun my/rust-format-buffer ()
  "Format the buffer in place with `rustfmt' via stdin/stdout, applied
through `replace-buffer-contents' (diff-based merge -- preserves point
and undo history, same pattern as `my/python-format-buffer'/
`my/cpp-format-buffer')."
  (interactive)
  (if (not (executable-find "rustfmt"))
      (message "rustfmt not found on PATH -- skipping format")
    (let ((out (generate-new-buffer " *rustfmt-output*")))
      (unwind-protect
          (if (zerop (call-process-region (point-min) (point-max) "rustfmt" nil out nil))
              (replace-buffer-contents out)
            (message "rustfmt: formatting failed, buffer left unchanged"))
        (kill-buffer out)))))

(add-hook 'rust-ts-mode-hook
          (lambda () (add-hook 'after-save-hook #'my/rust-format-buffer nil t)))

(defun my/rust--project-root ()
  "Project root for the current buffer, or `default-directory' if none."
  (or (and (fboundp 'projectile-project-root) (projectile-project-root))
      default-directory))

(defun my/rust--cargo (subcommand)
  "Run `cargo SUBCOMMAND' from the project root in a compilation buffer."
  (let ((default-directory (my/rust--project-root)))
    (compile (concat "cargo " subcommand))))

(defun my/rust-cargo-build () (interactive) (my/rust--cargo "build"))
(defun my/rust-cargo-test ()  (interactive) (my/rust--cargo "test"))
(defun my/rust-cargo-run ()   (interactive) (my/rust--cargo "run"))

;; `l r'/`l a'/`l f'/`l d' are already taken on the shared `eglot-mode-map'
;; menu (init-prog.el); these are cargo-specific, not eglot-generic, so
;; they go on `rust-ts-mode-map' directly instead -- same precedent as
;; cpp's `l g' compile-commands binding. `l R' (capital) for run avoids
;; colliding with `l r' (eglot-rename) on the coexisting minor-mode map.
(evil-define-key '(normal motion) rust-ts-mode-map
  (kbd "<leader>l b") #'my/rust-cargo-build
  (kbd "<leader>l t") #'my/rust-cargo-test
  (kbd "<leader>l R") #'my/rust-cargo-run)

(provide 'init-rust)
;;; init-rust.el ends here
