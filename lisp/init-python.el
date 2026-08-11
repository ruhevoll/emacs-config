;;; init-python.el --- Python editing: venv awareness, formatting -*- lexical-binding: t; -*-

;;; Commentary:
;; eglot + corfu already give Python full LSP completion via `pylsp'
;; (init-completion.el) -- this module is what makes that actually see
;; a project's own packages instead of the system Python, plus
;; format-on-save via `black' (both already installed, no new
;; dependencies). Hand-rolled rather than pulling in `pyvenv': the venv
;; detection is a five-line `locate-dominating-file' walk, and this
;; config already prefers small hand-rolled solutions over package
;; wrappers where the win is this thin (see HANDOFF.md's tone notes).

;;; Code:

(defun my/python--venv-at (parent name)
  "If PARENT/NAME looks like a real venv (has bin/python), return its
path; otherwise nil."
  (when parent
    (let ((venv (expand-file-name name parent)))
      (when (file-executable-p (expand-file-name "bin/python" venv))
        venv))))

(defun my/python-project-venv (&optional dir)
  "Venv root for the project containing DIR (or `default-directory'),
or nil. Looks for a `.venv' or `venv' subdirectory in DIR or any
ancestor -- matches how the venvs actually on disk are laid out (one
per project root: `Repositories/crypto/crypto/.venv',
`Repositories/crypto/DEX/.venv'), not a single global env."
  (let ((dir (or dir default-directory)))
    (or (my/python--venv-at (locate-dominating-file dir ".venv") ".venv")
        (my/python--venv-at (locate-dominating-file dir "venv") "venv"))))

(defun my/python-activate-project-venv ()
  "Buffer-locally prefer this project's own venv Python, if it has
one, over whatever `python3' resolves to on the system PATH -- affects
both `eglot-ensure' (pylsp) and `M-x run-python'."
  (when-let ((venv (my/python-project-venv)))
    (let ((bin (expand-file-name "bin" venv)))
      (setq-local exec-path (cons bin exec-path))
      (setq-local python-shell-interpreter (expand-file-name "python" bin))
      (message "Using project venv: %s" venv))))

;; Depth -90 (not load order) is what guarantees this runs before
;; `eglot-ensure''s hook (added at the default depth, 0, by
;; `init-completion.el''s `:hook') -- the venv needs to be on
;; `exec-path' *before* eglot goes looking for `pylsp'/`python3', or it
;; launches against system Python and never picks up the project's own
;; installed packages.
;;
;; `python-ts-mode-hook', not `python-mode-hook': init-treesit.el remaps
;; `python-mode' to `python-ts-mode' (a separate major mode, not derived
;; from `python-mode'), so `python-mode-hook' never fires once that
;; remap is active.
(add-hook 'python-ts-mode-hook #'my/python-activate-project-venv -90)

(defun my/python-format-buffer ()
  "Format the buffer in place with `black' via stdin/stdout, applied
through `replace-buffer-contents' (diff-based merge -- preserves point
and undo history far better than `erase-buffer'+`insert' or
`revert-buffer' would)."
  (interactive)
  (if (not (executable-find "black"))
      (message "black not found on PATH -- skipping format")
    (let ((out (generate-new-buffer " *black-output*")))
      (unwind-protect
          (if (zerop (call-process-region (point-min) (point-max) "black" nil out nil "-q" "-"))
              (replace-buffer-contents out)
            (message "black: formatting failed, buffer left unchanged"))
        (kill-buffer out)))))

(add-hook 'python-ts-mode-hook
          (lambda () (add-hook 'after-save-hook #'my/python-format-buffer nil t)))

(provide 'init-python)
;;; init-python.el ends here
