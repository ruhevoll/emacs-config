# Learning curriculum specification, version 1

This is the normative authoring contract for curricula consumed by
`init-learning.el`. A future human or AI author must follow this document and
run `M-x my/learning-validate-curriculum` before considering a curriculum
installable.

## Educational contract

A curriculum is one independent, linear course with a definite beginning and
end. It must not declare another curriculum as a machine-enforced prerequisite.
Any assumed background must be explained in prose in the manifest.

The `units` array in `curriculum.json` is the complete progression order. Every
unit must include a lesson and a mandatory examination. Unit N+1 remains locked
until the learner passes unit N's examination. Reading a lesson, completing an
exercise, time spent, and self-report are not substitutes for passing the exam.

Each unit lesson should contain these Org headings, in order:

1. `Objectives`
2. `Lesson`
3. `Worked Examples`
4. `Guided Practice`
5. `Independent Practice`
6. `Examination Preparation`
7. `Review`

Objectives must use observable verbs: implement, explain, derive, debug,
compare, analyze, or design. Avoid vague objectives such as "understand".
Lessons should teach reasoning and failure modes, not only syntax. Examples and
practice should progress from direct application to unfamiliar transfer.

An examination must sample the unit's stated objectives, use no tutor hints,
and have a declared passing score. Failed attempts are expected and may be
retried after study. Never put answers in `lesson.org` under an obvious answer
heading; explain the underlying ideas without duplicating examination items.

## Directory contract

```text
learn-subject/
├── curriculum.json
└── units/
    ├── 001-first-unit/
    │   ├── lesson.org
    │   ├── exercises.json       # optional; required for coding practice
    │   ├── starter/             # one project per coding exercise
    │   └── exam.json
    └── 002-second-unit/
        ├── lesson.org
        └── exam.json
```

IDs use lowercase ASCII letters, digits, and single hyphens. IDs are stable:
never reuse an ID for materially different content. Increment the curriculum
version when released content changes.

## `curriculum.json`

Required fields:

- `schema_version`: integer `1`.
- `id`: stable ID, conventionally `learn-subject`.
- `title`: human-readable title.
- `version`: curriculum content version.
- `description`: scope and intended endpoint.
- `assumed_background`: prose only; never an engine prerequisite.
- `units`: non-empty ordered array.

Curricula authored incrementally may set `development_status` to `draft` or
`pilot` and declare `planned_unit_count`. Passing the last currently authored
unit then records that pilot content is exhausted without claiming the whole
course is complete. Omit `development_status` or set it to `complete` only when
the manifest contains the entire course.

Each unit requires `id`, `title`, and a relative `path`. Paths must remain
inside the curriculum directory. Each path must contain readable `lesson.org`
and `exam.json` files.

## `exam.json`

Required fields:

- `passing_score`: number greater than 0 and at most 1.
- `questions`: non-empty array.

Every question requires a unique `id`, a `type`, a non-empty `prompt`, and an
`answer`. Supported version-1 types are:

- `multiple-choice`: also requires a `choices` array of at least two strings;
  `answer` must exactly equal one choice.
- `exact`: trimmed answer equality, case-insensitive by default. Set
  `case_sensitive` to `true` when case is part of the knowledge tested.
- `regexp`: `answer` is an Emacs regular expression matched against the
  learner's response. Keep accepted forms narrow enough to remain meaningful.

Questions must test knowledge rather than formatting trivia. Distractors should
represent plausible misconceptions. Do not use trick questions. A passing score
of 0.8–0.9 is typical; use 1.0 only when every item represents indispensable
safety or correctness knowledge.

Version 1 intentionally limits automatically scored examinations to objective
items. Coding exercises are executable and auditable, but remain practice unless
the unit examination also tests the relevant reasoning. A curriculum claiming
expert-level completion should eventually add rubric-reviewed capstones rather
than pretending objective questions and unit tests alone establish expertise.

## `exercises.json`

A unit may provide coding practice through `exercises.json`:

```json
{
  "exercises": [{
    "id": "implement-stack",
    "title": "Implement a stack",
    "instructions": "Implement push, pop, and peek without using list.append.",
    "required": true,
    "type": "coding",
    "language": "python",
    "starter": "starter/implement-stack",
    "entry_file": "stack.py",
    "test_command": ["python3", "-m", "unittest", "-q"]
  }]
}
```

Supported languages are `python`, `c`, `cpp`, `rust`, and `generic`. The starter
directory must be a complete ordinary project and the entry file must exist
inside it. Use the native project conventions so the existing Emacs IDE works:

- Python: source files plus optional `.venv`, `pyproject.toml`, and tests.
- C/C++: `CMakeLists.txt`, sources, headers, and tests.
- Rust: `Cargo.toml`, `src/`, and tests.

`test_command` is a non-empty JSON array containing the executable followed by
literal arguments. It is run without a shell during recorded submission. Do not
use shell metacharacters or place secrets/network/destructive actions in tests.
Curriculum tests are trusted executable code and run only after the learner
explicitly requests testing or confirms submission.

The engine copies a starter project once to
`~/Org/learning/workspaces/COURSE/UNIT/EXERCISE/`, adds a `.projectile` marker,
and never overwrites subsequent work. It opens `entry_file` normally, so
tree-sitter modes, Eglot, Corfu, formatting, Dape, language commands, Projectile,
Perspective, and vterm remain the same IDE used outside learning.

Exercise keys inside every source buffer in the project are `C-c C-i` for the
instructions, `C-c C-t` to run tests, and `C-c C-s` to submit. Submissions
record exit status, test output, and SHA-256 hashes of the workspace files. A
passing coding exercise does not bypass the mandatory unit examination.

When `required` is `true`, the learner cannot mark the lesson complete until a
passing submission exists. Optional exercises may omit the field or set it to
`false`.

## Compound examinations

An advanced unit may add a practical component to `exam.json`. Knowledge
questions run first. A knowledge pass creates a fresh practical project for that
attempt; failure closes the attempt without exposing the practical. The next
unit unlocks only after all machine checks and any declared rubric pass.

```json
{
  "passing_score": 0.85,
  "questions": ["..."],
  "practical": {
    "title": "Implement the protocol",
    "instructions": "Complete the package without changing its public API.",
    "starter": "assessment/starter",
    "entry_file": "src/package/core.py",
    "test_command": ["python3", "{assessment}/assessment/hidden_tests.py", "{workspace}"],
    "constraints": [
      {"id": "typecheck", "command": ["mypy", "--strict", "{workspace}/src"]}
    ],
    "rubric": [
      {"id": "design", "description": "The design has clear ownership boundaries", "max_score": 4}
    ],
    "rubric_passing_score": 0.75
  }
}
```

`{workspace}` expands to the fresh learner project. `{assessment}` expands to
the unit directory containing private evaluator assets. Commands are argv arrays
executed without a shell. Constraint commands are optional and every one must
exit successfully. Rubrics are optional; if present, an identified reviewer
must record scores with `C-c C-r` after machine checks pass.

`C-c C-r` compares the entered reviewer identity against
`my/learning-learner-identity` (or, if set, membership in
`my/learning-independent-reviewer-identities`) and honestly records a
`self_reviewed` boolean on the ledger entry rather than silently accepting
self-certification as indistinguishable from independent review. A reviewer
identity that is not distinct from the learner requires an explicit
confirmation and is recorded as `self_reviewed: true`; such an attempt is
personal audit evidence only and never sufficient alone for a high-stakes
claim (see the design policy in `learning/designs/learn-python-curriculum.md`,
"Examination and evidence policy").

Practical workspaces live under
`~/Org/learning/workspaces/examinations/COURSE/UNIT/ATTEMPT/`. They are never
reused. Private tests are not copied into them. Because curricula are local
files, this is separation from the normal learner workflow, not adversarial
security against a learner deliberately inspecting the curriculum directory.
Every attempt records the curriculum version and SHA-256 of `exam.json`, so an
assessment edit is detectable even if an author forgets to increment the
version.

## Installation and validation

Place a curriculum directory beneath either:

- `~/.emacs.d/learning/curricula/`, or
- `~/Org/learning/curricula/`.

Run `M-x my/learning-validate-curriculum` on its directory. Validation must pass
without warnings. Open the desk with `SPC o l`, start the curriculum, read the
lesson, press `C-c C-l`, and pass its examination to unlock the next unit.

Progress is stored as JSON beneath `~/Org/learning/state/`. Examination attempts
are appended to `attempts.jsonl`; resetting progress deliberately retains this
ledger.
