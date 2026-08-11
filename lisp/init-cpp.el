;;; init-cpp.el --- C/C++ editing: formatting, compile_commands.json -*- lexical-binding: t; -*-

;;; Commentary:
;; eglot + corfu already give C/C++ full LSP completion via `clangd'
;; (init-completion.el) -- but `clangd' needs a `compile_commands.json'
;; to resolve a real project's include paths and flags correctly;
;; without one it guesses and produces noisy false diagnostics on any
;; CMake project (confirmed: `Repositories/physics-sim/geometry' has a
;; `CMakeLists.txt' and no compile database). `clang-format' handles
;; format-on-save, same subprocess + `replace-buffer-contents' approach
;; as `my/python-format-buffer'.

;;; Code:

;; `c-ts-mode-map'/`c++-ts-mode-map' aren't bound until `c-ts-mode' is
;; actually loaded (same reasoning as the old `cc-mode' require this
;; replaced -- referencing them beforehand is void-variable) -- unlike
;; `python-mode-map'/`org-mode-map' elsewhere in this config, which are
;; already loaded by the time their modules run. init-treesit.el remaps
;; `c-mode'/`c++-mode' to `c-ts-mode'/`c++-ts-mode' (separate major
;; modes, not derived from the `cc-mode' ones), so this module targets
;; the ts-mode symbols throughout.
(require 'c-ts-mode)

;; `gdb-mi' (`M-x gdb', many-windows mode) is Emacs's own long-standing
;; native GDB UI -- registers, memory, and instruction-level
;; disassembly, none of which `dape' (init-debug.el) provides, since
;; DAP is source-level stepping only. Kept as a separate escape hatch
;; (`<leader>l G'), not a replacement for `<leader>l D': reach for this
;; one specifically when stepping over source lines isn't enough and
;; you need to see actual instructions.
(require 'gdb-mi)
(setq gdb-many-windows t)

(defun my/cpp-debug-gdb-mi ()
  "Launch `gdb-mi' (many-windows) in the current project's root.
`gdb-many-windows' has to be set (not let-bound) before calling `gdb':
the many-windows layout is applied asynchronously, after GDB actually
connects -- well after this function would otherwise have returned and
a dynamic `let' already unwound."
  (interactive)
  (let ((default-directory (or (and (fboundp 'projectile-project-root) (projectile-project-root))
                                default-directory)))
    (gdb (read-string "Run gdb (like this): " "gdb -i=mi "))))

(defun my/cpp-format-buffer ()
  "Format the buffer in place with `clang-format', applied through
`replace-buffer-contents' (diff-based merge -- preserves point and
undo history). `-assume-filename' tells clang-format the real
extension (it reads stdin, so it can't infer C vs. C++ or find a
project's own `.clang-format' style file otherwise)."
  (interactive)
  (if (not (executable-find "clang-format"))
      (message "clang-format not found on PATH -- skipping format")
    (let ((out (generate-new-buffer " *clang-format-output*"))
          (filename (or buffer-file-name (symbol-name major-mode))))
      (unwind-protect
          (if (zerop (call-process-region (point-min) (point-max) "clang-format" nil out nil
                                           (format "-assume-filename=%s" filename)))
              (replace-buffer-contents out)
            (message "clang-format: formatting failed, buffer left unchanged"))
        (kill-buffer out)))))

(dolist (hook '(c-ts-mode-hook c++-ts-mode-hook))
  (add-hook hook (lambda () (add-hook 'after-save-hook #'my/cpp-format-buffer nil t))))

(defun my/cpp-generate-compile-commands ()
  "Generate `compile_commands.json' for the current CMake project (a
`-DCMAKE_EXPORT_COMPILE_COMMANDS=ON' configure into a `build/'
subdirectory) and symlink it into the project root, where `clangd'
looks by default. Turns clangd's guessed-flags false diagnostics on a
real CMake project into accurate ones."
  (interactive)
  (let* ((root (or (and (fboundp 'projectile-project-root) (projectile-project-root))
                    default-directory))
         (cmakelists (expand-file-name "CMakeLists.txt" root)))
    (unless (file-exists-p cmakelists)
      (user-error "No CMakeLists.txt found at project root %s" root))
    (unless (executable-find "cmake")
      (user-error "cmake not found on PATH"))
    (let* ((build-dir (expand-file-name "build" root))
           (db (expand-file-name "compile_commands.json" build-dir))
           (link (expand-file-name "compile_commands.json" root)))
      (message "Configuring %s ..." root)
      (make-directory build-dir t)
      (let ((status (call-process "cmake" nil "*cmake-compile-commands*" nil
                                   "-S" root "-B" build-dir
                                   "-DCMAKE_EXPORT_COMPILE_COMMANDS=ON")))
        (if (not (zerop status))
            (progn (pop-to-buffer "*cmake-compile-commands*")
                   (user-error "cmake configure failed -- see *cmake-compile-commands*"))
          (unless (file-exists-p db)
            (user-error "cmake succeeded but %s wasn't produced" db))
          (when (or (file-symlink-p link) (file-exists-p link))
            (delete-file link))
          (make-symbolic-link db link t)
          (message "compile_commands.json linked at %s" link))))))

;; NOT a `dolist' over `(list c-ts-mode-map c++-ts-mode-map)':
;; `evil-define-key' is a macro that inspects its KEYMAP argument at
;; expansion time -- if it's a literal symbol, the expansion guards the
;; binding on `(boundp 'THAT-SYMBOL)' so it can defer until the keymap
;; loads. A dolist loop variable is *syntactically* a symbol too, so it
;; generated `(boundp 'map)' -- permanently nil for a lexical loop
;; variable, silently deferring the binding forever (confirmed: the
;; binding never took effect, with no error). Two literal calls,
;; matching every other `evil-define-key' call in this config, sidesteps
;; this entirely.
(evil-define-key '(normal motion) c-ts-mode-map
  (kbd "<leader>l g") #'my/cpp-generate-compile-commands
  (kbd "<leader>l G") #'my/cpp-debug-gdb-mi)
(evil-define-key '(normal motion) c++-ts-mode-map
  (kbd "<leader>l g") #'my/cpp-generate-compile-commands
  (kbd "<leader>l G") #'my/cpp-debug-gdb-mi)

(provide 'init-cpp)
;;; init-cpp.el ends here
