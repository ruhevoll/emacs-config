;;; early-init.el --- Pre-init frame & startup tuning -*- lexical-binding: t; -*-

;;; Commentary:
;; Runs before package.el and before the first frame is created, so frame
;; chrome is settled up front instead of flashing in after init.el loads.
;; package.el itself is bootstrapped explicitly in lisp/init-packages.el.

;;; Code:

(setq package-enable-at-startup nil)

;; Async native-compilation of third-party packages routinely emits
;; benign warnings (e.g. a soft `fboundp' dependency the byte-compiler
;; can't statically verify) that otherwise pop up a *Warnings* buffer
;; mid-session for no actionable reason. Compilation errors still show
;; up in *Compile-Log*; this only silences the popup for warnings.
(setq native-comp-async-report-warnings-errors nil)

(setq frame-title-format nil)
(setq inhibit-startup-screen t)
(menu-bar-mode -1)
(tool-bar-mode -1)
(scroll-bar-mode -1)

(add-to-list 'default-frame-alist '(undecorated . t))
(add-to-list 'default-frame-alist '(internal-border-width . 0))
(add-to-list 'default-frame-alist '(left-fringe . 0))
(add-to-list 'default-frame-alist '(right-fringe . 0))

;;; early-init.el ends here
