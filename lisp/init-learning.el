;;; init-learning.el --- Linear, auditable learning curricula -*- lexical-binding: t; -*-

;;; Commentary:
;; A curriculum-independent learning engine.  Curricula are data directories
;; conforming to learning/CURRICULUM-SPEC.md.  Courses are independent and
;; linear; every unit has a mandatory examination, and unit N+1 is unlocked
;; only after unit N's examination is passed.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'org)
(require 'seq)
(require 'subr-x)

(defgroup my-learning nil
  "Linear learning curricula."
  :group 'applications)

(defcustom my/learning-curriculum-directories
  (list (locate-user-emacs-file "learning/curricula")
        (expand-file-name "learning/curricula" (or (bound-and-true-p org-directory)
                                                    "~/Org")))
  "Directories searched for curriculum packages.
The first entry contains curricula shipped with this configuration; the
second is intended for personal curricula outside the Emacs config."
  :type '(repeat directory)
  :group 'my-learning)

(defcustom my/learning-state-directory
  (expand-file-name "learning/state" (or (bound-and-true-p org-directory) "~/Org"))
  "Directory holding progress JSON and the append-only attempt ledger."
  :type 'directory
  :group 'my-learning)

(defcustom my/learning-workspace-directory
  (expand-file-name "learning/workspaces" (or (bound-and-true-p org-directory) "~/Org"))
  "Root for persistent coding-exercise projects.
Starter projects are copied here once; subsequent visits reopen the learner's
existing work without overwriting it."
  :type 'directory
  :group 'my-learning)

(defcustom my/learning-learner-identity user-login-name
  "The learner's own identity string.
Used only to detect and honestly flag self-administered rubric review; see
`my/learning-review-examination'."
  :type 'string
  :group 'my-learning)

(defcustom my/learning-independent-reviewer-identities nil
  "Identities treated as independent of the learner for rubric review.
When non-nil, any reviewer identity not in this list is treated as a
self-review even if it differs textually from `my/learning-learner-identity'.
Leave nil to only compare against the learner's own identity."
  :type '(repeat string)
  :group 'my-learning)

(defconst my/learning-buffer-name "*Learning*")
(defvar my/learning--courses nil)
(defvar-local my/learning--lesson-course-id nil)
(defvar-local my/learning--lesson-unit-id nil)
(defvar-local my/learning--exercise-course-id nil)
(defvar-local my/learning--exercise-unit-id nil)
(defvar-local my/learning--exercise-id nil)
(defvar-local my/learning--activity-kind nil)
(defvar-local my/learning--exam-attempt-id nil)

(defvar my/learning-exercise-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "C-c C-t") #'my/learning-test-current-project)
    (define-key map (kbd "C-c C-s") #'my/learning-submit-current-project)
    (define-key map (kbd "C-c C-i") #'my/learning-show-exercise-instructions)
    (define-key map (kbd "C-c C-r") #'my/learning-review-examination)
    map)
  "Keys available in every source buffer of a learning exercise project.")

(define-minor-mode my/learning-exercise-mode
  "Project-local controls for a Learning coding exercise."
  :lighter " Learn"
  :keymap my/learning-exercise-mode-map)

(define-error 'my/learning-invalid-curriculum "Invalid learning curriculum")

;; JSON helpers -------------------------------------------------------

(defun my/learning--json-read (file)
  (with-temp-buffer
    (insert-file-contents file)
    (json-parse-buffer :object-type 'hash-table :array-type 'list
                       :null-object nil :false-object :json-false)))

(defun my/learning--json-write (file object)
  "Atomically write OBJECT as pretty JSON to FILE."
  (make-directory (file-name-directory file) t)
  (let ((tmp (make-temp-file (expand-file-name ".learning-" (file-name-directory file)))))
    (unwind-protect
        (progn
          (with-temp-file tmp
            (let ((json-encoding-pretty-print t))
              (insert (json-serialize object :null-object nil :false-object :json-false))
              (insert "\n")))
          (rename-file tmp file t))
      (when (file-exists-p tmp) (delete-file tmp)))))

(defun my/learning--now ()
  (format-time-string "%Y-%m-%dT%H:%M:%S%z"))

(defun my/learning--id-valid-p (id)
  (and (stringp id) (string-match-p "\\`[a-z0-9]+\\(?:-[a-z0-9]+\\)*\\'" id)))

(defun my/learning--require (condition format-string &rest args)
  (unless condition
    (signal 'my/learning-invalid-curriculum
            (list (apply #'format format-string args)))))

(defun my/learning--inside-p (file root)
  (let ((file (file-truename file))
        (root (file-name-as-directory (file-truename root))))
    (string-prefix-p root file)))

;; Discovery and validation ------------------------------------------

(defun my/learning--validate-question (question exam-file seen)
  (let ((id (gethash "id" question))
        (type (gethash "type" question))
        (prompt (gethash "prompt" question)))
    (my/learning--require (my/learning--id-valid-p id)
                          "%s: invalid question id %S" exam-file id)
    (my/learning--require (not (gethash id seen))
                          "%s: duplicate question id %s" exam-file id)
    (puthash id t seen)
    (my/learning--require (and (stringp prompt) (not (string-empty-p prompt)))
                          "%s: question %s has no prompt" exam-file id)
    (my/learning--require (member type '("multiple-choice" "exact" "regexp"))
                          "%s: question %s has unsupported type %S" exam-file id type)
    (pcase type
      ("multiple-choice"
       (let ((choices (gethash "choices" question))
             (answer (gethash "answer" question)))
         (my/learning--require (and (listp choices) (>= (length choices) 2)
                                    (seq-every-p #'stringp choices))
                               "%s: question %s needs at least two choices" exam-file id)
         (my/learning--require (member answer choices)
                               "%s: question %s answer is not a choice" exam-file id)))
      ((or "exact" "regexp")
       (my/learning--require (stringp (gethash "answer" question))
                             "%s: question %s needs a string answer" exam-file id)))))

(defun my/learning--validate-exam (file unit-id)
  (my/learning--require (file-readable-p file)
                        "Unit %s is missing mandatory exam.json" unit-id)
  (let* ((exam (my/learning--json-read file))
         (questions (gethash "questions" exam))
         (passing (gethash "passing_score" exam))
         (seen (make-hash-table :test #'equal)))
    (my/learning--require (and (numberp passing) (> passing 0) (<= passing 1))
                          "%s: passing_score must be in (0, 1]" file)
    (my/learning--require (and (listp questions) questions)
                          "%s: examination has no questions" file)
    (dolist (question questions)
      (my/learning--require (hash-table-p question) "%s: malformed question" file)
      (my/learning--validate-question question file seen))
    (when-let ((practical (gethash "practical" exam)))
      (my/learning--require (hash-table-p practical)
                            "%s: practical must be an object" file)
      (let* ((exam-dir (file-name-directory file))
             (starter-name (gethash "starter" practical))
             (starter (and (stringp starter-name)
                           (expand-file-name starter-name exam-dir)))
             (entry (gethash "entry_file" practical))
             (command (gethash "test_command" practical))
             (constraints (gethash "constraints" practical))
             (rubric (gethash "rubric" practical)))
        (my/learning--require (and (stringp (gethash "title" practical))
                                   (not (string-empty-p (gethash "title" practical))))
                              "%s: practical needs a title" file)
        (my/learning--require (and (stringp (gethash "instructions" practical))
                                   (not (string-empty-p (gethash "instructions" practical))))
                              "%s: practical needs instructions" file)
        (my/learning--require (and starter (file-directory-p starter)
                                   (my/learning--inside-p starter exam-dir))
                              "%s: practical has unsafe/missing starter" file)
        (my/learning--require (and (stringp entry)
                                   (file-readable-p (expand-file-name entry starter))
                                   (my/learning--inside-p (expand-file-name entry starter) starter))
                              "%s: practical has unsafe/missing entry_file" file)
        (my/learning--validate-command command file "practical test_command")
        (dolist (constraint constraints)
          (my/learning--require (and (hash-table-p constraint)
                                     (my/learning--id-valid-p (gethash "id" constraint)))
                                "%s: malformed practical constraint" file)
          (my/learning--validate-command (gethash "command" constraint) file
                                         (format "constraint %s" (gethash "id" constraint))))
        (when rubric
          (my/learning--require (and (listp rubric) rubric)
                                "%s: rubric must be non-empty" file)
          (dolist (criterion rubric)
            (my/learning--require
             (and (hash-table-p criterion)
                  (my/learning--id-valid-p (gethash "id" criterion))
                  (stringp (gethash "description" criterion))
                  (numberp (gethash "max_score" criterion))
                  (> (gethash "max_score" criterion) 0))
             "%s: malformed rubric criterion" file))
          (my/learning--require
           (let ((threshold (gethash "rubric_passing_score" practical)))
             (and (numberp threshold) (> threshold 0) (<= threshold 1)))
           "%s: rubric_passing_score must be in (0, 1]" file))
        (puthash "_starter" starter practical)
        (puthash "_assessment_directory" exam-dir practical)))
    (puthash "_file" file exam)
    exam))

(defun my/learning--validate-command (command file label)
  "Validate COMMAND as a shell-free argv array for FILE and LABEL."
  (my/learning--require
   (and (listp command) command
        (seq-every-p (lambda (arg)
                       (and (stringp arg) (not (string-empty-p arg))))
                     command))
   "%s: %s must be a non-empty string array" file label))

(defun my/learning--validate-exercises (file unit-dir)
  "Validate optional coding exercises FILE beneath UNIT-DIR."
  (when (file-exists-p file)
    (let* ((data (my/learning--json-read file))
           (exercises (gethash "exercises" data))
           (seen (make-hash-table :test #'equal)))
      (my/learning--require (and (listp exercises) exercises)
                            "%s: exercises must be non-empty" file)
      (dolist (exercise exercises)
        (let* ((id (gethash "id" exercise))
               (type (gethash "type" exercise))
               (starter-name (gethash "starter" exercise))
               (starter (and (stringp starter-name)
                             (expand-file-name starter-name unit-dir)))
               (entry (gethash "entry_file" exercise))
               (command (gethash "test_command" exercise)))
          (my/learning--require (my/learning--id-valid-p id)
                                "%s: invalid exercise id %S" file id)
          (my/learning--require (not (gethash id seen))
                                "%s: duplicate exercise id %s" file id)
          (puthash id t seen)
          (my/learning--require (equal type "coding")
                                "%s: exercise %s has unsupported type %S" file id type)
          (my/learning--require (and (stringp (gethash "title" exercise))
                                     (not (string-empty-p (gethash "title" exercise))))
                                "%s: exercise %s needs a title" file id)
          (my/learning--require (and (stringp (gethash "instructions" exercise))
                                     (not (string-empty-p (gethash "instructions" exercise))))
                                "%s: exercise %s needs instructions" file id)
          (my/learning--require (member (gethash "language" exercise)
                                        '("python" "cpp" "c" "rust" "generic"))
                                "%s: exercise %s has unsupported language" file id)
          (my/learning--require (memq (gethash "required" exercise) '(nil t :json-false))
                                "%s: exercise %s required must be boolean" file id)
          (my/learning--require (and starter (file-directory-p starter)
                                     (my/learning--inside-p starter unit-dir))
                                "%s: exercise %s has unsafe/missing starter directory" file id)
          (my/learning--require (and (stringp entry)
                                     (file-readable-p (expand-file-name entry starter))
                                     (my/learning--inside-p
                                      (expand-file-name entry starter) starter))
                                "%s: exercise %s has unsafe/missing entry_file" file id)
          (my/learning--validate-command command file
                                         (format "exercise %s test_command" id))
          (puthash "_starter" starter exercise)))
      exercises)))

(defun my/learning--validate-course-dir (directory)
  "Validate and return a normalized course object for DIRECTORY.
Signals `my/learning-invalid-curriculum' on any contract violation."
  (let* ((root (file-name-as-directory (expand-file-name directory)))
         (manifest-file (expand-file-name "curriculum.json" root)))
    (my/learning--require (file-readable-p manifest-file)
                          "%s has no curriculum.json" root)
    (let* ((manifest (my/learning--json-read manifest-file))
           (version (gethash "schema_version" manifest))
           (id (gethash "id" manifest))
           (title (gethash "title" manifest))
           (units (gethash "units" manifest))
           (seen (make-hash-table :test #'equal)))
      (my/learning--require (equal version 1) "%s: unsupported schema_version %S" root version)
      (my/learning--require (my/learning--id-valid-p id) "%s: invalid course id %S" root id)
      (my/learning--require (and (stringp title) (not (string-empty-p title)))
                            "%s: title is required" root)
      (my/learning--require (and (listp units) units) "%s: units must be non-empty" root)
      (dolist (unit units)
        (let* ((uid (gethash "id" unit))
               (path (gethash "path" unit))
               (udir (and (stringp path) (expand-file-name path root)))
               (lesson (and udir (expand-file-name "lesson.org" udir)))
               (exam-file (and udir (expand-file-name "exam.json" udir))))
          (my/learning--require (my/learning--id-valid-p uid)
                                "%s: invalid unit id %S" root uid)
          (my/learning--require (not (gethash uid seen)) "%s: duplicate unit id %s" root uid)
          (puthash uid t seen)
          (my/learning--require (and (stringp (gethash "title" unit))
                                     (not (string-empty-p (gethash "title" unit))))
                                "%s: unit %s needs a title" root uid)
          (my/learning--require (and udir (file-directory-p udir)
                                     (my/learning--inside-p udir root))
                                "%s: unit %s has unsafe/missing path" root uid)
          (my/learning--require (file-readable-p lesson)
                                "%s: unit %s is missing lesson.org" root uid)
          (puthash "_directory" udir unit)
          (puthash "_exam" (my/learning--validate-exam exam-file uid) unit)
          (puthash "_exercises"
                   (my/learning--validate-exercises
                    (expand-file-name "exercises.json" udir) udir)
                   unit)))
      (puthash "_directory" root manifest)
      manifest)))

;;;###autoload
(defun my/learning-validate-curriculum (directory)
  "Interactively validate the curriculum in DIRECTORY."
  (interactive "DValidate curriculum directory: ")
  (let ((course (my/learning--validate-course-dir directory)))
    (message "Valid curriculum: %s (%d units)"
             (gethash "title" course) (length (gethash "units" course)))
    course))

(defun my/learning-refresh-curricula ()
  "Rediscover valid curricula and return them.
Invalid directories are reported but do not prevent other courses loading."
  (interactive)
  (setq my/learning--courses nil)
  (dolist (parent my/learning-curriculum-directories)
    (when (file-directory-p parent)
      (dolist (entry (directory-files parent t directory-files-no-dot-files-regexp))
        (when (file-directory-p entry)
          (condition-case err
              (let ((course (my/learning--validate-course-dir entry)))
                (unless (assoc (gethash "id" course) my/learning--courses)
                  (push (cons (gethash "id" course) course) my/learning--courses)))
            (my/learning-invalid-curriculum
             (display-warning 'my-learning (error-message-string err) :warning)))))))
  (setq my/learning--courses
        (sort my/learning--courses
              (lambda (a b) (string< (gethash "title" (cdr a))
                                      (gethash "title" (cdr b))))))
  (when (called-interactively-p 'interactive)
    (message "Found %d valid curricula" (length my/learning--courses)))
  my/learning--courses)

(defun my/learning--courses ()
  (or my/learning--courses (my/learning-refresh-curricula)))

(defun my/learning--course (id)
  (or (cdr (assoc id (my/learning--courses)))
      (user-error "Unknown curriculum: %s" id)))

(defun my/learning--read-course (&optional prompt)
  (let* ((courses (my/learning--courses))
         (choices (mapcar (lambda (cell)
                            (cons (format "%s  (%s)" (gethash "title" (cdr cell)) (car cell))
                                  (car cell)))
                          courses)))
    (unless choices (user-error "No valid curricula found"))
    (cdr (assoc (completing-read (or prompt "Curriculum: ") choices nil t) choices))))

;; Persistent progress and ledger ------------------------------------

(defun my/learning--progress-file (course-id)
  (expand-file-name (concat course-id ".json") my/learning-state-directory))

(defun my/learning--ledger-file ()
  (expand-file-name "attempts.jsonl" my/learning-state-directory))

(defun my/learning--new-progress (course)
  (let ((p (make-hash-table :test #'equal))
        (statuses (make-hash-table :test #'equal))
        (exercises (make-hash-table :test #'equal))
        (pending-exams (make-hash-table :test #'equal)))
    (puthash "schema_version" 1 p)
    (puthash "course_id" (gethash "id" course) p)
    (puthash "course_version" (or (gethash "version" course) "unversioned") p)
    (puthash "started_at" (my/learning--now) p)
    (puthash "completed_at" nil p)
    (cl-loop for unit in (gethash "units" course) for index from 0
             do (puthash (gethash "id" unit) (if (= index 0) "available" "locked") statuses))
    (puthash "units" statuses p)
    (puthash "exercises" exercises p)
    (puthash "pending_exams" pending-exams p)
    p))

(defun my/learning--load-progress (course &optional create)
  (let ((file (my/learning--progress-file (gethash "id" course))))
    (cond ((file-readable-p file)
           (let ((progress (my/learning--json-read file)))
             ;; Forward-compatible migration for progress created before
             ;; coding exercises were added to schema version 1.
             (unless (hash-table-p (gethash "exercises" progress))
               (puthash "exercises" (make-hash-table :test #'equal) progress))
             (unless (hash-table-p (gethash "pending_exams" progress))
               (puthash "pending_exams" (make-hash-table :test #'equal) progress))
             progress))
          (create
           (let ((p (my/learning--new-progress course)))
             (my/learning--json-write file p) p))
          (t nil))))

(defun my/learning--save-progress (progress)
  (my/learning--json-write
   (my/learning--progress-file (gethash "course_id" progress)) progress))

(defun my/learning--append-attempt (attempt)
  (make-directory my/learning-state-directory t)
  (with-temp-buffer
    (insert (json-serialize attempt :null-object nil :false-object :json-false) "\n")
    (write-region (point-min) (point-max) (my/learning--ledger-file) t 'silent)))

(defun my/learning--unit-status (progress unit)
  (gethash (gethash "id" unit) (gethash "units" progress)))

(defun my/learning--set-unit-status (progress unit status)
  (puthash (gethash "id" unit) status (gethash "units" progress)))

(defun my/learning--current-unit (course progress)
  (seq-find (lambda (unit)
              (member (my/learning--unit-status progress unit)
                      '("available" "studying" "exam-ready")))
            (gethash "units" course)))

;; Coding exercise projects ------------------------------------------

(defun my/learning--find-unit (course unit-id)
  (or (seq-find (lambda (unit) (equal (gethash "id" unit) unit-id))
                (gethash "units" course))
      (user-error "Unknown unit: %s" unit-id)))

(defun my/learning--find-exercise (unit exercise-id)
  (or (seq-find (lambda (exercise) (equal (gethash "id" exercise) exercise-id))
                (gethash "_exercises" unit))
      (user-error "Unknown coding exercise: %s" exercise-id)))

(defun my/learning--exercise-workspace (course unit exercise)
  (expand-file-name
   (mapconcat #'identity
              (list (gethash "id" course) (gethash "id" unit) (gethash "id" exercise)) "/")
   my/learning-workspace-directory))

(defun my/learning--write-project-marker (workspace course unit &optional exercise extra)
  (let ((marker (expand-file-name ".projectile" workspace)))
    (unless (file-exists-p marker)
      (with-temp-file marker
        (insert "# Learning exercise project\n"))))
  (let ((metadata (make-hash-table :test #'equal)))
    (puthash "course_id" (gethash "id" course) metadata)
    (puthash "unit_id" (gethash "id" unit) metadata)
    (when exercise (puthash "exercise_id" (gethash "id" exercise) metadata))
    (puthash "kind" (or (and extra (gethash "kind" extra)) "practice") metadata)
    (when-let ((attempt-id (and extra (gethash "attempt_id" extra))))
      (puthash "attempt_id" attempt-id metadata))
    (my/learning--json-write (expand-file-name ".learning-exercise.json" workspace)
                             metadata)))

(defun my/learning--ensure-workspace (course unit exercise)
  "Create EXERCISE's persistent project once and return its directory."
  (let ((workspace (my/learning--exercise-workspace course unit exercise)))
    (unless (file-directory-p workspace)
      (make-directory (file-name-directory (directory-file-name workspace)) t)
      (copy-directory (gethash "_starter" exercise) workspace nil nil t))
    (my/learning--write-project-marker workspace course unit exercise)
    workspace))

(defun my/learning--enable-exercise-buffer ()
  "Enable Learning controls when the visited file belongs to an exercise."
  (when-let* ((file buffer-file-name)
              (root (locate-dominating-file file ".learning-exercise.json"))
              (metadata-file (expand-file-name ".learning-exercise.json" root))
              (metadata (ignore-errors (my/learning--json-read metadata-file))))
    (setq-local my/learning--exercise-course-id (gethash "course_id" metadata)
                my/learning--exercise-unit-id (gethash "unit_id" metadata)
                my/learning--exercise-id (gethash "exercise_id" metadata)
                my/learning--activity-kind (or (gethash "kind" metadata) "practice")
                my/learning--exam-attempt-id (gethash "attempt_id" metadata))
    (my/learning-exercise-mode 1)))

(add-hook 'find-file-hook #'my/learning--enable-exercise-buffer)

(defun my/learning--exercise-progress-key (unit exercise)
  (format "%s/%s" (gethash "id" unit) (gethash "id" exercise)))

(defun my/learning--set-exercise-status (progress unit exercise status)
  (puthash (my/learning--exercise-progress-key unit exercise) status
           (gethash "exercises" progress)))

(defun my/learning--read-exercise (unit)
  (let* ((exercises (gethash "_exercises" unit))
         (choices (mapcar (lambda (exercise)
                            (cons (format "%s  (%s)" (gethash "title" exercise)
                                          (gethash "language" exercise))
                                  (gethash "id" exercise)))
                          exercises)))
    (unless choices (user-error "This unit has no coding exercises"))
    (cdr (assoc (completing-read "Coding exercise: " choices nil t) choices))))

(defun my/learning-open-exercise (&optional course-id unit-id exercise-id)
  "Open a coding exercise as an ordinary project in the existing IDE."
  (interactive)
  (let* ((id (or course-id my/learning--lesson-course-id (my/learning--read-course)))
         (course (my/learning--course id))
         (progress (or (my/learning--load-progress course)
                       (user-error "Course is not started")))
         (unit (if unit-id (my/learning--find-unit course unit-id)
                 (or (my/learning--current-unit course progress)
                     (user-error "Course is complete"))))
         (status (my/learning--unit-status progress unit)))
    (when (string= status "locked") (user-error "That unit is locked"))
    (let* ((eid (or exercise-id (my/learning--read-exercise unit)))
           (exercise (my/learning--find-exercise unit eid))
           (workspace (my/learning--ensure-workspace course unit exercise))
           (entry (expand-file-name (gethash "entry_file" exercise) workspace)))
      (my/learning--set-exercise-status progress unit exercise "in-progress")
      (my/learning--save-progress progress)
      ;; Perspective and Projectile are optional integration surfaces.  The
      ;; source file is still opened normally, so major-mode hooks and Eglot
      ;; work even if either package is temporarily unavailable.
      (when (fboundp 'persp-switch)
        (persp-switch (directory-file-name workspace)))
      (when (fboundp 'projectile-add-known-project)
        (projectile-add-known-project workspace))
      (find-file entry)
      (setq-local my/learning--exercise-course-id id
                  my/learning--exercise-unit-id (gethash "id" unit)
                  my/learning--exercise-id eid
                  my/learning--activity-kind "practice")
      (setq-local default-directory workspace)
      (my/learning-exercise-mode 1)
      (message "%s · C-c C-i instructions · C-c C-t test · C-c C-s submit"
               (gethash "title" exercise)))))

(defun my/learning--current-exercise ()
  (unless (and my/learning--exercise-course-id my/learning--exercise-unit-id
               my/learning--exercise-id)
    (user-error "This buffer is not a Learning coding exercise"))
  (let* ((course (my/learning--course my/learning--exercise-course-id))
         (unit (my/learning--find-unit course my/learning--exercise-unit-id))
         (exercise (my/learning--find-exercise unit my/learning--exercise-id)))
    (list course unit exercise (my/learning--exercise-workspace course unit exercise))))

(defun my/learning--current-practical ()
  "Return (COURSE UNIT EXAM PRACTICAL WORKSPACE PENDING) at point."
  (unless (and (equal my/learning--activity-kind "practical-exam")
               my/learning--exercise-course-id my/learning--exercise-unit-id
               my/learning--exam-attempt-id)
    (user-error "This buffer is not a practical examination workspace"))
  (let* ((course (my/learning--course my/learning--exercise-course-id))
         (unit (my/learning--find-unit course my/learning--exercise-unit-id))
         (exam (gethash "_exam" unit))
         (practical (gethash "practical" exam))
         (progress (my/learning--load-progress course))
         (pending (gethash (gethash "id" unit) (gethash "pending_exams" progress))))
    (unless (and pending
                 (equal (gethash "attempt_id" pending) my/learning--exam-attempt-id))
      (user-error "This examination attempt is no longer active"))
    (list course unit exam practical
          (file-name-as-directory
           (locate-dominating-file default-directory ".learning-exercise.json"))
          pending)))

(defun my/learning--command-string (exercise)
  (mapconcat #'shell-quote-argument (gethash "test_command" exercise) " "))

(defun my/learning-show-exercise-instructions ()
  "Display instructions for the current practice or practical exam."
  (interactive)
  (let ((activity
         (if (equal my/learning--activity-kind "practical-exam")
             (pcase-let ((`(,_course ,_unit ,_exam ,practical ,_workspace ,_pending)
                          (my/learning--current-practical)))
               practical)
           (pcase-let ((`(,_course ,_unit ,exercise ,_workspace)
                        (my/learning--current-exercise)))
             exercise))))
    (with-current-buffer (get-buffer-create "*Learning exercise instructions*")
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert (format "%s\n\n%s\n\nC-c C-t runs tests. C-c C-s records a submission.\n"
                        (gethash "title" activity) (gethash "instructions" activity)))
        (special-mode))
      (display-buffer (current-buffer)))))

(defun my/learning-test-current-project ()
  "Test the current practice project or practical examination."
  (interactive)
  (if (equal my/learning--activity-kind "practical-exam")
      (my/learning-test-practical)
    (my/learning-test-exercise)))

(defun my/learning-submit-current-project ()
  "Submit the current practice project or practical examination."
  (interactive)
  (if (equal my/learning--activity-kind "practical-exam")
      (my/learning-submit-practical)
    (my/learning-submit-exercise)))

(defun my/learning-test-exercise ()
  "Run the current exercise's tests in a compilation buffer."
  (interactive)
  (pcase-let ((`(,_course ,_unit ,exercise ,workspace) (my/learning--current-exercise)))
    (save-some-buffers t (lambda ()
                           (and buffer-file-name
                                (my/learning--inside-p buffer-file-name workspace))))
    (let ((default-directory workspace)
          (compilation-buffer-name-function
           (lambda (_) (format "*Learning test: %s*" (gethash "id" exercise)))))
      (compilation-start (my/learning--command-string exercise)))))

(defun my/learning--run-exercise-tests (exercise workspace)
  "Synchronously run EXERCISE tests in WORKSPACE and return (STATUS OUTPUT)."
  (let ((result (my/learning--run-command (gethash "test_command" exercise)
                                           workspace workspace)))
    (list (gethash "exit_status" result) (gethash "output" result))))

(defun my/learning--expand-command-arg (arg workspace assessment-directory)
  (let ((expanded arg))
    (setq expanded (string-replace "{workspace}" (directory-file-name workspace) expanded))
    (setq expanded (string-replace "{assessment}"
                                   (directory-file-name assessment-directory) expanded))
    expanded))

(defun my/learning--run-command (command workspace assessment-directory)
  "Run shell-free COMMAND in WORKSPACE and return a JSON-ready result object.
Literal `{workspace}' and `{assessment}' placeholders are expanded in argv."
  (let* ((expanded (mapcar (lambda (arg)
                             (my/learning--expand-command-arg
                              arg workspace assessment-directory))
                           command))
         (program (car expanded))
         (args (cdr expanded))
         (resolved (or (executable-find program)
                       (let ((local (expand-file-name program workspace)))
                         (and (file-executable-p local) local))))
         (output (generate-new-buffer " *learning-command-output*"))
         (result (make-hash-table :test #'equal)))
    (unless resolved (user-error "Test executable not found: %s" program))
    (unwind-protect
        (let ((default-directory workspace))
          (let ((status (apply #'process-file resolved nil output nil args)))
            (puthash "command" (vconcat expanded) result)
            (puthash "exit_status" status result)
            (puthash "output" (with-current-buffer output (buffer-string)) result)
            result))
      (kill-buffer output))))

(defun my/learning--artifact-hashes (workspace)
  "Return a JSON-ready vector of learner-source hashes under WORKSPACE."
  (vconcat
   (delq nil
         (mapcar
          (lambda (file)
            (unless (or (member (file-name-nondirectory file)
                                '(".projectile" ".learning-exercise.json"))
                        (string-match-p
                         "/\\(?:\\.git\\|\\.venv\\|venv\\|build\\|target\\|__pycache__\\)/"
                         file))
              (let ((item (make-hash-table :test #'equal)))
                (puthash "path" (file-relative-name file workspace) item)
                (puthash "sha256"
                         (with-temp-buffer
                           (set-buffer-multibyte nil)
                           (insert-file-contents-literally file)
                           (secure-hash 'sha256 (current-buffer)))
                         item)
                item)))
          (directory-files-recursively workspace "." nil)))))

(defun my/learning--file-sha256 (file)
  (with-temp-buffer
    (set-buffer-multibyte nil)
    (insert-file-contents-literally file)
    (secure-hash 'sha256 (current-buffer))))

(defun my/learning--directory-sha256 (directory)
  "Hash the names and contents of all regular files below DIRECTORY."
  (secure-hash
   'sha256
   (mapconcat
    (lambda (file)
      (format "%s\0%s" (file-relative-name file directory)
              (my/learning--file-sha256 file)))
    (sort (directory-files-recursively directory "." nil) #'string<)
    "\0")))

(defun my/learning-submit-exercise ()
  "Run tests and record an auditable submission for the current exercise."
  (interactive)
  (pcase-let* ((`(,course ,unit ,exercise ,workspace) (my/learning--current-exercise))
               (progress (my/learning--load-progress course)))
    (save-some-buffers t (lambda ()
                           (and buffer-file-name
                                (my/learning--inside-p buffer-file-name workspace))))
    (unless (yes-or-no-p "Run tests and record this coding submission? ")
      (user-error "Submission cancelled"))
    (pcase-let ((`(,status ,output) (my/learning--run-exercise-tests exercise workspace)))
      (let ((passed (and (integerp status) (zerop status)))
            (attempt (make-hash-table :test #'equal)))
        (puthash "schema_version" 1 attempt)
        (puthash "attempt_id" (format "%s-%06x" (format-time-string "%Y%m%dT%H%M%S")
                                                 (random #xFFFFFF)) attempt)
        (puthash "course_id" (gethash "id" course) attempt)
        (puthash "course_version" (or (gethash "version" course) "unversioned") attempt)
        (puthash "unit_id" (gethash "id" unit) attempt)
        (puthash "exercise_id" (gethash "id" exercise) attempt)
        (puthash "kind" "coding-exercise" attempt)
        (puthash "finished_at" (my/learning--now) attempt)
        (puthash "test_command" (vconcat (gethash "test_command" exercise)) attempt)
        (puthash "exit_status" status attempt)
        (puthash "passed" (if passed t :json-false) attempt)
        (puthash "test_output" output attempt)
        (puthash "artifacts" (my/learning--artifact-hashes workspace) attempt)
        (my/learning--append-attempt attempt)
        (my/learning--set-exercise-status progress unit exercise
                                          (if passed "passed" "in-progress"))
        (my/learning--save-progress progress)
        (with-current-buffer (get-buffer-create "*Learning submission*")
          (let ((inhibit-read-only t))
            (erase-buffer)
            (insert (format "%s — %s\n\n%s"
                            (gethash "title" exercise)
                            (if passed "PASSED" "FAILED") output))
            (compilation-mode))
          (display-buffer (current-buffer)))
        (message "Coding submission %s; evidence recorded" (if passed "passed" "failed"))))))

;; Lessons and examinations ------------------------------------------

(defun my/learning-start-course (&optional course-id)
  "Start COURSE-ID, creating its progress record."
  (interactive)
  (let* ((id (or course-id (my/learning--read-course "Start curriculum: ")))
         (course (my/learning--course id))
         (existing (my/learning--load-progress course)))
    (when existing (user-error "%s is already started" (gethash "title" course)))
    (my/learning--save-progress (my/learning--new-progress course))
    (message "Started %s" (gethash "title" course))
    (my/learning-continue id)))

(defun my/learning--lesson-file (unit)
  (expand-file-name "lesson.org" (gethash "_directory" unit)))

(defun my/learning-open-current-lesson (&optional course-id)
  "Open the current lesson in COURSE-ID."
  (interactive)
  (let* ((id (or course-id (my/learning--read-course)))
         (course (my/learning--course id))
         (progress (or (my/learning--load-progress course)
                       (user-error "Course is not started")))
         (unit (my/learning--current-unit course progress)))
    (unless unit (user-error "No current lesson; course may be complete"))
    (when (string= (my/learning--unit-status progress unit) "available")
      (my/learning--set-unit-status progress unit "studying")
      (my/learning--save-progress progress))
    (let ((buffer (find-file (my/learning--lesson-file unit))))
      (with-current-buffer buffer
        (setq-local my/learning--lesson-course-id id
                    my/learning--lesson-unit-id (gethash "id" unit))
        (local-set-key (kbd "C-c C-l") #'my/learning-finish-lesson)
        (local-set-key (kbd "C-c C-e") #'my/learning-open-exercise))
      (message "C-c C-e coding exercise · C-c C-l finish lesson"))))

(defun my/learning-finish-lesson ()
  "Mark the current lesson studied and make its mandatory exam available."
  (interactive)
  (unless (and my/learning--lesson-course-id my/learning--lesson-unit-id)
    (user-error "This is not a Learning lesson buffer"))
  (let* ((course (my/learning--course my/learning--lesson-course-id))
         (progress (my/learning--load-progress course))
         (unit (seq-find (lambda (u) (equal (gethash "id" u) my/learning--lesson-unit-id))
                         (gethash "units" course))))
    (unless (member (my/learning--unit-status progress unit) '("studying" "exam-ready"))
      (user-error "Unit is not currently being studied"))
    (let ((missing
           (seq-filter
            (lambda (exercise)
              (and (eq (gethash "required" exercise) t)
                   (not (equal
                         (gethash (my/learning--exercise-progress-key unit exercise)
                                  (gethash "exercises" progress))
                         "passed"))))
            (gethash "_exercises" unit))))
      (when missing
        (user-error "Required coding exercises not passed: %s"
                    (mapconcat (lambda (exercise) (gethash "title" exercise))
                               missing ", "))))
    (my/learning--set-unit-status progress unit "exam-ready")
    (my/learning--save-progress progress)
    (message "Lesson complete. The unit examination is now required")))

(defun my/learning--ask-question (question number total)
  (let* ((prompt (gethash "prompt" question))
         (type (gethash "type" question))
         (full (format "[%d/%d] %s " number total prompt)))
    (pcase type
      ("multiple-choice" (completing-read full (gethash "choices" question) nil t))
      (_ (read-string full)))))

(defun my/learning--answer-correct-p (question answer)
  (let ((type (gethash "type" question))
        (expected (gethash "answer" question))
        (case-fold-search (not (eq (gethash "case_sensitive" question) t))))
    (pcase type
      ("regexp" (and (string-match-p expected answer) t))
      (_ (string= (if case-fold-search (downcase (string-trim answer)) (string-trim answer))
                  (if case-fold-search (downcase (string-trim expected)) (string-trim expected)))))))

(defun my/learning--unlock-after-pass (course progress unit)
  (let* ((units (gethash "units" course))
         (position (cl-position unit units :test #'eq))
         (next (nth (1+ position) units)))
    (my/learning--set-unit-status progress unit "passed")
    (if next
        (my/learning--set-unit-status progress next "available")
      (if (equal (or (gethash "development_status" course) "complete") "complete")
          (puthash "completed_at" (my/learning--now) progress)
        (puthash "content_exhausted_at" (my/learning--now) progress)))))

(defun my/learning--attempt-id ()
  (format "%s-%06x" (format-time-string "%Y%m%dT%H%M%S") (random #xFFFFFF)))

(defun my/learning--practical-workspace (course unit attempt-id)
  (expand-file-name
   (mapconcat #'identity
              (list "examinations" (gethash "id" course)
                    (gethash "id" unit) attempt-id)
              "/")
   my/learning-workspace-directory))

(defun my/learning--create-practical-workspace (course unit practical attempt-id)
  "Create and open a fresh practical examination project."
  (let* ((workspace (my/learning--practical-workspace course unit attempt-id))
         (metadata (make-hash-table :test #'equal))
         (entry (expand-file-name (gethash "entry_file" practical) workspace)))
    (when (file-exists-p workspace)
      (user-error "Refusing to reuse examination workspace: %s" workspace))
    (make-directory (file-name-directory (directory-file-name workspace)) t)
    (copy-directory (gethash "_starter" practical) workspace nil nil t)
    (puthash "kind" "practical-exam" metadata)
    (puthash "attempt_id" attempt-id metadata)
    (my/learning--write-project-marker workspace course unit nil metadata)
    (when (fboundp 'persp-switch)
      (persp-switch (directory-file-name workspace)))
    (when (fboundp 'projectile-add-known-project)
      (projectile-add-known-project workspace))
    (find-file entry)
    (setq-local default-directory workspace)
    (my/learning-exercise-mode 1)
    (message "%s · fresh practical exam · C-c C-i instructions · C-c C-s submit"
             (gethash "title" practical))
    workspace))

(defun my/learning--resume-practical-workspace (course unit pending)
  (let* ((practical (gethash "practical" (gethash "_exam" unit)))
         (attempt-id (gethash "attempt_id" pending))
         (workspace (my/learning--practical-workspace course unit attempt-id))
         (entry (expand-file-name (gethash "entry_file" practical) workspace)))
    (unless (file-readable-p entry)
      (user-error "Active practical workspace is missing: %s" workspace))
    (when (fboundp 'persp-switch) (persp-switch (directory-file-name workspace)))
    (find-file entry)
    (setq-local default-directory workspace)
    (my/learning-exercise-mode 1)
    (message "Resumed practical examination (%s)" (gethash "phase" pending))))

(defun my/learning-test-practical ()
  "Refuse formative hidden-test feedback during a practical examination."
  (interactive)
  (user-error "Practical examinations expose no test feedback before submission; use C-c C-s"))

(defun my/learning--finish-compound-exam (course progress unit passed)
  (remhash (gethash "id" unit) (gethash "pending_exams" progress))
  (when passed (my/learning--unlock-after-pass course progress unit))
  (my/learning--save-progress progress))

(defun my/learning-submit-practical ()
  "Submit the active fresh practical exam and run private checks once."
  (interactive)
  (pcase-let* ((`(,course ,unit ,exam ,practical ,workspace ,_active-pending)
                (my/learning--current-practical))
               (progress (my/learning--load-progress course))
               (pending (gethash (gethash "id" unit) (gethash "pending_exams" progress)))
               (assessment (gethash "_assessment_directory" practical)))
    (unless (equal (gethash "phase" pending) "practical")
      (user-error "This practical is not awaiting a submission"))
    (save-some-buffers t (lambda ()
                           (and buffer-file-name
                                (my/learning--inside-p buffer-file-name workspace))))
    (unless (yes-or-no-p "Submit this practical examination? Hidden checks run once. ")
      (user-error "Submission cancelled"))
    (let* ((test-result (my/learning--run-command
                         (gethash "test_command" practical) workspace assessment))
           (constraint-results
            (mapcar
             (lambda (constraint)
               (let ((result (my/learning--run-command
                              (gethash "command" constraint) workspace assessment)))
                 (puthash "id" (gethash "id" constraint) result)
                 result))
             (gethash "constraints" practical)))
           (tests-passed (let ((status (gethash "exit_status" test-result)))
                           (and (integerp status) (zerop status))))
           (constraints-passed
            (seq-every-p (lambda (result)
                           (let ((status (gethash "exit_status" result)))
                             (and (integerp status) (zerop status))))
                         constraint-results))
           (machine-passed (and tests-passed constraints-passed))
           (rubric (gethash "rubric" practical))
           (attempt (make-hash-table :test #'equal)))
      (puthash "schema_version" 1 attempt)
      (puthash "attempt_id" (gethash "attempt_id" pending) attempt)
      (puthash "course_id" (gethash "id" course) attempt)
      (puthash "course_version" (or (gethash "version" course) "unversioned") attempt)
      (puthash "unit_id" (gethash "id" unit) attempt)
      (puthash "kind" "practical-examination" attempt)
      (puthash "finished_at" (my/learning--now) attempt)
      (puthash "machine_passed" (if machine-passed t :json-false) attempt)
      (puthash "test_result" test-result attempt)
      (puthash "constraint_results" (vconcat constraint-results) attempt)
      (puthash "artifacts" (my/learning--artifact-hashes workspace) attempt)
      (puthash "assessment_sha256" (my/learning--file-sha256 (gethash "_file" exam)) attempt)
      (puthash "assessment_tree_sha256"
               (my/learning--directory-sha256 assessment) attempt)
      (puthash "awaiting_rubric" (if (and machine-passed rubric) t :json-false) attempt)
      (my/learning--append-attempt attempt)
      (cond
       ((not machine-passed)
        (my/learning--finish-compound-exam course progress unit nil)
        (message "Practical examination failed; attempt closed and evidence recorded"))
       (rubric
        (puthash "phase" "awaiting-review" pending)
        (my/learning--save-progress progress)
        (message "Machine checks passed; independent rubric review is now required (C-c C-r)"))
       (t
        (my/learning--finish-compound-exam course progress unit t)
        (message "Compound examination passed; next unit unlocked")))
      (with-current-buffer (get-buffer-create "*Learning examination result*")
        (let ((inhibit-read-only t))
          (erase-buffer)
          (insert (format "Machine checks: %s\n\n%s"
                          (if machine-passed "PASSED" "FAILED")
                          (gethash "output" test-result)))
          (special-mode))
        (display-buffer (current-buffer))))))

(defun my/learning--self-review-p (reviewer)
  "Return non-nil when REVIEWER is not evidence of an independent review.
Comparison is case-insensitive. When
`my/learning-independent-reviewer-identities' is set, REVIEWER must appear
in that list to count as independent; otherwise REVIEWER must simply differ
from `my/learning-learner-identity'."
  (if my/learning-independent-reviewer-identities
      (not (member (downcase reviewer)
                   (mapcar #'downcase my/learning-independent-reviewer-identities)))
    (string-equal (downcase reviewer) (downcase my/learning-learner-identity))))

(defun my/learning-review-examination ()
  "Record an identified reviewer's rubric for the active practical exam."
  (interactive)
  (pcase-let* ((`(,course ,unit ,_exam ,practical ,_workspace ,_active-pending)
                (my/learning--current-practical))
               (progress (my/learning--load-progress course))
               (pending (gethash (gethash "id" unit) (gethash "pending_exams" progress)))
               (rubric (gethash "rubric" practical)))
    (unless rubric (user-error "This examination has no manual rubric"))
    (unless (equal (gethash "phase" pending) "awaiting-review")
      (user-error "Machine checks must pass before rubric review"))
    (let* ((reviewer (string-trim (read-string "Reviewer identity: ")))
           (self-review (my/learning--self-review-p reviewer))
           (earned 0.0) (possible 0.0) scores)
      (when (string-empty-p reviewer) (user-error "Reviewer identity is required"))
      (when self-review
        (unless (yes-or-no-p
                 (concat "This reviewer identity is not distinct from the learner, so it "
                         "cannot serve as independent evidence. Record it as a self-review "
                         "for personal audit purposes only (never sufficient alone for a "
                         "high-stakes claim)? "))
          (user-error "Rubric review cancelled; provide an independent reviewer identity")))
      (dolist (criterion rubric)
        (let* ((maximum (float (gethash "max_score" criterion)))
               (score (read-number
                       (format "%s (0–%g): " (gethash "description" criterion) maximum))))
          (unless (and (>= score 0) (<= score maximum))
            (user-error "Rubric score must be between 0 and %g" maximum))
          (cl-incf earned score)
          (cl-incf possible maximum)
          (let ((item (make-hash-table :test #'equal)))
            (puthash "criterion_id" (gethash "id" criterion) item)
            (puthash "score" score item)
            (puthash "max_score" maximum item)
            (push item scores))))
      (let* ((ratio (/ earned possible))
             (threshold (gethash "rubric_passing_score" practical))
             (passed (>= ratio threshold))
             (review (make-hash-table :test #'equal)))
        (puthash "schema_version" 1 review)
        (puthash "attempt_id" (gethash "attempt_id" pending) review)
        (puthash "course_id" (gethash "id" course) review)
        (puthash "course_version" (or (gethash "version" course) "unversioned") review)
        (puthash "unit_id" (gethash "id" unit) review)
        (puthash "kind" "practical-rubric-review" review)
        (puthash "reviewer" reviewer review)
        (puthash "self_reviewed" (if self-review t :json-false) review)
        (puthash "notes" (read-string "Review notes: ") review)
        (puthash "finished_at" (my/learning--now) review)
        (puthash "score" ratio review)
        (puthash "passing_score" threshold review)
        (puthash "passed" (if passed t :json-false) review)
        (puthash "criteria" (vconcat (nreverse scores)) review)
        (my/learning--append-attempt review)
        (my/learning--finish-compound-exam course progress unit passed)
        (message "Rubric review %s (%.0f%%)%s; attempt closed%s"
                 (if passed "passed" "failed") (* 100 ratio)
                 (if self-review " [self-reviewed]" "")
                 (if passed "; next unit unlocked" ""))))))

(defun my/learning-start-examination (&optional course-id)
  "Administer the mandatory examination for COURSE-ID's current unit."
  (interactive)
  (let* ((id (or course-id (my/learning--read-course "Examination for: ")))
         (course (my/learning--course id))
         (progress (or (my/learning--load-progress course)
                       (user-error "Course is not started")))
         (unit (my/learning--current-unit course progress)))
    (unless unit (user-error "No examination is currently due"))
    (unless (string= (my/learning--unit-status progress unit) "exam-ready")
      (user-error "Finish the current lesson before taking its examination"))
    (when (gethash (gethash "id" unit) (gethash "pending_exams" progress))
      (user-error "A practical examination attempt is already active; use Continue"))
    (let* ((exam (gethash "_exam" unit))
           (questions (gethash "questions" exam))
           (total (length questions))
           (started (my/learning--now))
           answers (correct 0))
      (unless (yes-or-no-p (format "Begin %s examination (%d questions, no hints)? "
                                   (gethash "title" unit) total))
        (user-error "Examination cancelled"))
      (cl-loop for question in questions for n from 1
               for answer = (my/learning--ask-question question n total)
               for ok = (my/learning--answer-correct-p question answer)
               do (push (let ((record (make-hash-table :test #'equal)))
                          (puthash "question_id" (gethash "id" question) record)
                          (puthash "answer" answer record)
                          (puthash "correct" (if ok t :json-false) record)
                          record)
                        answers)
               when ok do (cl-incf correct))
      (let* ((score (/ (float correct) total))
             (passing (gethash "passing_score" exam))
             (passed (>= score passing))
             (attempt-id (my/learning--attempt-id))
             (practical (gethash "practical" exam))
             (attempt (make-hash-table :test #'equal)))
        (puthash "schema_version" 1 attempt)
        (puthash "attempt_id" attempt-id attempt)
        (puthash "course_id" id attempt)
        (puthash "course_version" (or (gethash "version" course) "unversioned") attempt)
        (puthash "unit_id" (gethash "id" unit) attempt)
        (puthash "kind" (if practical "knowledge-examination" "unit-examination") attempt)
        (puthash "started_at" started attempt)
        (puthash "finished_at" (my/learning--now) attempt)
        (puthash "score" score attempt)
        (puthash "passing_score" passing attempt)
        (puthash "assessment_sha256" (my/learning--file-sha256 (gethash "_file" exam)) attempt)
        (puthash "passed" (if passed t :json-false) attempt)
        ;; `json-serialize' treats Lisp lists as JSON objects/alists; arrays
        ;; must be vectors (unlike `json-parse-buffer', which we deliberately
        ;; ask to return lists for convenient curriculum traversal).
        (puthash "answers" (vconcat (nreverse answers)) attempt)
        (my/learning--append-attempt attempt)
        (cond
         ((not passed)
          (my/learning-open)
          (message "Knowledge examination not passed: %.0f%% (required %.0f%%)"
                   (* 100 score) (* 100 passing)))
         ((not practical)
          ;; Backward-compatible knowledge-only examination.
          (my/learning--unlock-after-pass course progress unit)
          (my/learning--save-progress progress)
          (my/learning-open)
          (message "Passed: %.0f%% — next unit unlocked" (* 100 score)))
         (t
          (let ((pending (make-hash-table :test #'equal)))
            (puthash "attempt_id" attempt-id pending)
            (puthash "phase" "practical" pending)
            (puthash "knowledge_score" score pending)
            (puthash "started_at" started pending)
            (puthash (gethash "id" unit) pending (gethash "pending_exams" progress))
            (my/learning--save-progress progress)
            (my/learning--create-practical-workspace
             course unit practical attempt-id))))))))

(defun my/learning-continue (&optional course-id)
  "Continue COURSE-ID at its next required action."
  (interactive)
  (let* ((id (or course-id (my/learning--read-course "Continue curriculum: ")))
         (course (my/learning--course id))
         (progress (my/learning--load-progress course)))
    (unless progress
      (if (yes-or-no-p "This curriculum is not started. Start it? ")
          (my/learning-start-course id)
        (user-error "Course not started")))
    (when progress
      (let ((unit (my/learning--current-unit course progress)))
        (cond
         ((gethash "completed_at" progress)
          (message "%s is complete" (gethash "title" course)))
         ((gethash "content_exhausted_at" progress)
          (message "%s: all currently authored pilot content is complete; more units are planned"
                   (gethash "title" course)))
         ((null unit) (user-error "Course has no available unit"))
         ((gethash (gethash "id" unit) (gethash "pending_exams" progress))
          (my/learning--resume-practical-workspace
           course unit (gethash (gethash "id" unit) (gethash "pending_exams" progress))))
         ((string= (my/learning--unit-status progress unit) "exam-ready")
          (my/learning-start-examination id))
         (t (my/learning-open-current-lesson id)))))))

;; Desk and audit views -----------------------------------------------

(defun my/learning--course-summary (course)
  (let* ((progress (my/learning--load-progress course))
         (units (gethash "units" course))
         (passed (if progress
                     (cl-count "passed" units :key (lambda (u) (my/learning--unit-status progress u))
                               :test #'string=)
                   0))
         (current (and progress (my/learning--current-unit course progress))))
    (cond
     ((null progress) (format "not started  ·  0/%d units" (length units)))
     ((gethash "completed_at" progress) (format "complete  ·  %d/%d units" passed (length units)))
     ((gethash "content_exhausted_at" progress)
      (format "pilot content complete  ·  %d/%d authored  ·  %d planned"
              passed (length units) (or (gethash "planned_unit_count" course) (length units))))
     (t (format "%s  ·  %d/%d units  ·  %s"
                (my/learning--unit-status progress current) passed (length units)
                (gethash "title" current))))))

(defun my/learning--button (label action &rest properties)
  (apply #'insert-text-button label 'action action 'follow-link t
         'face 'link 'help-echo label properties))

(defun my/learning--render ()
  (let ((inhibit-read-only t))
    (erase-buffer)
    (insert (propertize "Learning\n" 'face '(:height 1.5 :weight bold :foreground "#D97757")))
    (insert "Linear curricula · every unit requires a passing examination\n\n")
    (if-let ((courses (my/learning--courses)))
        (dolist (cell courses)
          (let* ((id (car cell)) (course (cdr cell))
                 (progress (my/learning--load-progress course)))
            (insert (propertize (gethash "title" course) 'face '(:weight bold :height 1.1)) "\n  ")
            (insert (my/learning--course-summary course) "\n  ")
            (if progress
                (my/learning--button "Continue" (lambda (_) (my/learning-continue id)))
              (my/learning--button "Start" (lambda (_) (my/learning-start-course id))))
            (insert "   ")
            (my/learning--button "Progress" (lambda (_) (my/learning-show-progress id)))
            (insert "\n\n")))
      (insert "No valid curricula found. See learning/CURRICULUM-SPEC.md.\n"))
    (insert "\nKeys: RET activate · g refresh · c continue · v validate · q quit\n")
    (goto-char (point-min))))

(define-derived-mode my/learning-mode special-mode "Learning"
  "Major mode for the Learning Desk."
  (setq-local truncate-lines nil)
  (define-key my/learning-mode-map (kbd "g") #'my/learning-open)
  (define-key my/learning-mode-map (kbd "c") #'my/learning-continue)
  (define-key my/learning-mode-map (kbd "v") #'my/learning-validate-curriculum)
  (define-key my/learning-mode-map (kbd "q") #'quit-window))

;;;###autoload
(defun my/learning-open ()
  "Open or refresh the Learning Desk."
  (interactive)
  (my/learning-refresh-curricula)
  (let ((buffer (get-buffer-create my/learning-buffer-name)))
    (with-current-buffer buffer
      (unless (derived-mode-p 'my/learning-mode) (my/learning-mode))
      (my/learning--render))
    (pop-to-buffer buffer)))

(defun my/learning-show-progress (&optional course-id)
  "Show the ordered unit progress for COURSE-ID."
  (interactive)
  (let* ((id (or course-id (my/learning--read-course)))
         (course (my/learning--course id))
         (progress (my/learning--load-progress course))
         (buffer (get-buffer-create (format "*Learning: %s*" (gethash "title" course)))))
    (with-current-buffer buffer
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert (format "%s\n\n" (gethash "title" course)))
        (cl-loop for unit in (gethash "units" course) for n from 1
                 do (insert (format "%2d. %-20s %s\n" n (gethash "title" unit)
                                    (if progress (upcase (my/learning--unit-status progress unit))
                                      "NOT STARTED"))))
        (special-mode)))
    (pop-to-buffer buffer)))

(defun my/learning-reset-course (course-id)
  "Reset COURSE-ID after explicit confirmation.
The attempt ledger is retained for auditability."
  (interactive (list (my/learning--read-course "Reset curriculum: ")))
  (let* ((course (my/learning--course course-id))
         (file (my/learning--progress-file course-id)))
    (unless (file-exists-p file) (user-error "Course is not started"))
    (when (yes-or-no-p (format "Reset all progress for %s? Attempts remain in ledger. "
                               (gethash "title" course)))
      (delete-file file)
      (message "Reset %s; attempt ledger retained" (gethash "title" course)))))

(provide 'init-learning)
;;; init-learning.el ends here
