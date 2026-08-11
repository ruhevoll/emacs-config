# `learn-python`: advanced Python curriculum design

Status: curriculum blueprint; lessons and exercise assets are not yet authored  
Curriculum schema target: learning engine v1 plus the required extensions listed below  
Course style: linear, cumulative, examination-gated, IDE-first  
Primary audience: a programmer who has completed one introductory Python course  

## 1. Purpose and standard of completion

This is a course in fluent, idiomatic, modern Python—not a survey of syntax and
not a framework tutorial. Its center of gravity is the language model: protocols,
object behavior, functions as objects, typing, iteration, concurrency, and
metaprogramming. It takes broad inspiration from the coverage of Luciano
Ramalho's *Fluent Python*, second edition, while using an original organization,
projects, explanations, and assessments.

The course is complete when the learner can independently:

- Predict Python behavior from the data model instead of trial and error.
- Choose data structures according to semantics, complexity, and memory use.
- Design clean APIs around protocols, composition, callables, iteration, and
  context management.
- Reason precisely about identity, aliasing, mutation, closures, descriptors,
  inheritance, method resolution, and class creation.
- Apply useful static typing without confusing annotations with runtime checks.
- Build and diagnose synchronous, threaded, process-based, and asynchronous
  programs and explain why a concurrency model fits the workload.
- Read unfamiliar library-quality Python and navigate to definitions, callers,
  diagnostics, tests, and documentation inside Emacs.
- Build, test, debug, profile, package, and maintain a multi-module Python
  project using the configured Emacs IDE rather than a simplified course editor.
- Explain design choices and rejected alternatives, including their correctness,
  performance, maintainability, and typing consequences.

Completion is evidence of advanced command of core Python. It does not by itself
claim expertise in web development, data science, machine learning, scientific
computing, or operations; those belong in independent curricula.

Expected effort is approximately 300–450 focused hours. This is deliberately
large. Advancement is based on demonstrated work rather than elapsed time.

## 2. Reference coverage

The verified *Fluent Python*, second edition table of contents has five parts and
24 chapters:

1. Data structures: the data model; sequences; mappings and sets; Unicode and
   bytes; data class builders; references, mutability, and object lifetime.
2. Functions as objects: first-class functions; function typing; decorators and
   closures; function-oriented design patterns.
3. Classes and protocols: Pythonic objects; sequence special methods;
   interfaces, protocols, and ABCs; inheritance and mixins; advanced typing;
   operator overloading.
4. Control flow: iterators and generators; context managers and pattern
   matching; concurrency models; executors; asynchronous programming.
5. Metaprogramming: dynamic attributes and properties; descriptors; class
   creation and metaclasses.

This curriculum covers that conceptual territory but does not reproduce the
book's text, examples, exercise sequence, or chapter boundaries. It adds an IDE
on-ramp, systematic testing/debugging, cumulative maintenance tasks, performance
work, packaging, and an original capstone.

## 3. Course mechanics

The units below are completed strictly in order. Each unit contains:

1. Retrieval warm-up from earlier units.
2. Conceptual lesson with executable demonstrations.
3. Code-reading and prediction questions.
4. Guided implementation.
5. Independent multi-file coding exercise.
6. Debugging or maintenance exercise using unfamiliar code.
7. Examination preparation without duplicated exam answers.
8. Mandatory closed-hint unit examination.
9. Short reflection identifying errors, surprises, and future review targets.

Every unit examination has two required components:

- A knowledge component covering explanation, prediction, API interpretation,
  and design judgment.
- A practical component completed in the normal Emacs Python IDE. It includes
  hidden tests and may include type-checking, linting, performance, or mutation
  constraints in addition to functional tests.

A unit passes only when both components pass. The default thresholds are 85% on
the knowledge component and all required practical tests. Safety/correctness
invariants marked essential must all pass. A failed attempt remains auditable,
and the next unit remains locked.

Exercises may allow graduated hints. Examinations allow no tutor hints. Opening
a hint during an examination invalidates the attempt and returns the learner to
practice. Later examinations deliberately retest earlier material.

## 4. Learning-engine examination capabilities

The engine was extended after this blueprint was drafted and now provides the
assessment mechanisms this curriculum requires:

- `required: true` coding exercises that must pass before a unit becomes
  `exam-ready`.
- A practical examination project distinct from practice workspaces.
- Hidden or read-only test assets that are not exposed in the starter project.
- A compound unit result: knowledge score plus practical test result.
- Examination attempt workspaces created fresh for every attempt.
- Optional time, memory, type-check, lint, and coverage constraints.
- A manual rubric record for explanations and design reviews, without permitting
  self-certification as the sole evidence.
- Curriculum-version and assessment-hash evidence so changed tests cannot
  silently reinterpret old attempts.

These capabilities are implemented in `init-learning.el` and specified in
`learning/CURRICULUM-SPEC.md`. `learn-python` remains a design only because its
lessons and assessment assets have not yet been authored, not because the engine
lacks the required examination gates.

## 5. Linear curriculum

### Unit 0 — Python and Emacs fluency boot camp

**Revised 2026-08-10.** The original version of this section (below the line)
described a *refresher* for someone who already knew first-semester Python and
just needed the configured Emacs IDE to become habitual. Piloting that version
showed it assumed real prior fluency with both Evil and Python — a wall of
Evil commands presented as a reference table before use, and exercises
(multi-module refactor/debugging labs) that assumed comfort with several
Python idioms at once. It was rewritten from scratch for a learner who has
never used Emacs and never written Python, teaching each mechanic exactly
where it is first needed instead of up front, with graded single-concept
exercises (print/f-strings, arithmetic, `if`/`elif`/`else`, `for` loops over
lists, a function calling another function, then one small single-bug
debugging exercise) and a single-file practical, dropping the multi-file
IDE-navigation practical and the Evil-command-table drilling entirely.

**Known gap left by the rewrite, not yet addressed:** the new Unit 0 does not
teach `class`/`self`/`__init__` syntax, exceptions, imports/modules, or file
I/O at all — Unit 1 (`python-object-model`) currently assumes the reader
already knows basic class-definition syntax without teaching it from scratch.
Whoever picks this up next should either add a short class-syntax-from-zero
segment to Unit 0 (or a thin Unit 0.5) before Unit 1 is someone's actual next
step, or fold a "here is what `class`/`self` mean" primer into the start of
Unit 1 itself.

Exit standard (revised): NORMAL vs. INSERT state and the save/test/submit
workflow are comfortable; the learner can write a small function using a
variable, a conditional, and a loop, and can read a failing test's message
well enough to find and fix the responsible line. Later units teach Python
from there — they no longer need to reteach the editor or the test workflow.

---

*Original 2026-08-09 version, superseded above but kept for reference:*

Purpose: refresh first-semester Python while making the configured Emacs IDE and
Evil editing motions habitual enough that tooling does not obstruct later work.

Topics:

- Values, names, expressions, statements, scalar types, truthiness, and `None`.
- Strings, lists, tuples, dictionaries, sets, indexing, slicing, and mutation.
- Conditionals, loops, comprehensions, functions, parameters, return values,
  exceptions, imports, modules, classes, and basic file I/O.
- A minimal project layout with application modules and tests.
- Reading tracebacks and distinguishing syntax, name, type, value, assertion,
  import, and attribute errors.
- Evil states; entering/exiting insert mode; counts; operators plus motions;
  text objects; search; repeat; undo/redo; registers; visual selections; marks;
  joins; indentation; substitutions; macros; and command-line operations.
- Emacs buffers, windows, files, projects, perspectives, minibuffer completion,
  Consult search, Treemacs, Imenu, compilation buffers, help, and `M-o`.
- Existing Python workflow: tree-sitter mode, Eglot diagnostics/completion,
  Eldoc, rename, code actions, formatting, project `.venv` discovery, pytest,
  vterm, Magit, Dape, and the `SPC l` language menu.

Practice:

- Motion drills performed in real Python source rather than arbitrary prose.
- Navigate an unfamiliar five-module program without using the mouse.
- Repair imports, branching, collection operations, functions, and exceptions.
- Write a small command-line text statistics package with tests.
- Set a breakpoint, inspect state, step through a defect, fix it, rerun tests,
  format the project, and inspect the diff.
- Record which operations still require conscious key recall.

Examination:

- Timed but generous navigation/editing practical using an unfamiliar project.
- First-semester Python knowledge and code-prediction section.
- Multi-file bug-fix submission requiring tests, formatting, and debugger use.
- Oral/written explanation of the debugging path and relevant Python behavior.

Exit standard: basic Python and ordinary IDE operations are reliable; later
units will teach Python, not pause to reteach file navigation or test execution.

### Unit 1 — The Python object and data model

Topics: objects, types, identity, special-method lookup, truth testing,
representations, iteration hooks, numeric emulation, containment, callable
objects, and the relationship between syntax, built-ins, and protocols.

Practice: implement a small immutable value object and a collection-like domain
object; trace which special methods expressions invoke; diagnose incorrect
direct calls to dunder methods.

Examination: predict dispatch behavior and implement a tested domain type with
correct `repr`, equality, truth, length, containment, and iteration semantics.

### Unit 2 — Sequences, unpacking, and structural matching

Topics: sequence categories; mutability; comprehensions and generator
expressions; tuple records; extended and nested unpacking; slicing objects;
stride and slice assignment; aliasing traps in repeated nested sequences;
sorting; arrays, deques, and memory views; sequence patterns and guards.

Practice: transform records through comprehensions and matching; build a
slice-aware view; benchmark list, deque, and array choices; repair aliasing and
augmented-assignment defects.

Examination: multi-representation data pipeline with hidden boundary, mutation,
unpacking, and pattern-matching cases plus written structure-choice analysis.

### Unit 3 — Mappings, sets, hashing, and namespaces

Topics: hashability and equality contracts; mapping construction, unpacking,
union, views, missing-key strategies, `defaultdict`, `__missing__`, `Counter`,
`ChainMap`, `UserDict`, immutable views, set algebra, mapping patterns, and
practical hash-table behavior.

Practice: implement a normalized-key mapping by composition or `UserDict`;
build a layered configuration; express joins/deduplication as set operations;
find a broken mutable/hash implementation.

Examination: configuration and indexing package requiring correct missing-key,
view, merge, normalization, and set-algebra semantics.

### Unit 4 — Text, Unicode, bytes, and binary boundaries

Topics: code points versus bytes; encodings; encode/decode failure modes;
Unicode normalization and case folding; collation; Unicode categories and the
database; byte-oriented APIs; regular expressions; filesystem encodings;
binary parsing; and explicit text/binary boundaries.

Practice: ingest dirty multilingual data; normalize identifiers without
destroying display text; parse and emit a small binary format; reproduce and
fix environment-dependent encoding bugs.

Examination: robust text/binary import tool tested with malformed bytes,
combining characters, confusables, BOMs, and non-ASCII paths.

### Unit 5 — Records, data classes, and pattern-friendly models

Topics: plain classes, `namedtuple`, `NamedTuple`, `dataclass`; annotations as
metadata; fields, defaults and factories; post-init validation; class variables;
init-only variables; frozen and slotted records; ordering/hash decisions;
instance matching; and when data classes become an anemic-model smell.

Practice: evolve raw dictionaries into several record representations; compare
their APIs and memory; create validated immutable records; separate parsing DTOs
from behavior-rich domain objects.

Examination: model a versioned event format and defend representation choices
under mutation, matching, serialization, and typing constraints.

### Unit 6 — Identity, mutability, copying, and object lifetime

Topics: names as references; identity versus equality; aliasing; shallow and
deep copy; tuple-relative immutability; call-by-sharing; mutable defaults;
defensive copying; `del`; reachability, garbage collection, weak references;
and selected CPython interning/caching behaviors that must not become contracts.

Practice: draw reference diagrams before executing code; repair shared-state
bugs across modules; implement controlled copy behavior; use weak references in
a cache without relying on finalization timing.

Examination: diagnose an object-graph corruption bug and implement safe ownership
boundaries with an explanation of every alias that remains.

### Unit 7 — Functions as first-class objects and expressive APIs

Topics: function objects, higher-order functions, callable categories,
`operator`, `partial`, positional-only and keyword-only parameters, variadic
interfaces, signatures, annotations, introspection, callable instances, and API
compatibility during signature evolution.

Practice: refactor conditional orchestration into composed callables; build a
signature-aware command dispatcher; design APIs that prevent argument-order
mistakes.

Examination: extensible transformation pipeline supporting functions, partials,
methods, and callable objects, with introspection and compatibility tests.

### Unit 8 — Practical gradual typing

Topics: what static typing does and does not prove; `Any`; unions and optionals;
collection versus abstract collection annotations; tuples and mappings;
`Iterable`; `Callable`; `Never`/no-return concepts; type variables; static
protocols; narrowing; strictness; stub boundaries; and tests as the complement
to imperfect typing.

Practice: progressively type an untyped multi-module package; replace concrete
types with capability-oriented ones; interpret and fix type-checker diagnostics
without casts that merely silence errors.

Examination: strict type-check plus runtime tests on a generic transformation
library, with written justification for `Any`, union, protocol, and abstraction
choices.

### Unit 9 — Scope, closures, decorators, and generic dispatch

Topics: LEGB lookup; local-variable determination; closure cells; `nonlocal`;
decorator evaluation versus invocation; metadata preservation; stacked and
parameterized decorators; caches; registration; single dispatch; descriptor
effects on methods; and stateful callable alternatives.

Practice: inspect closure state; fix late binding; implement timing, retry, and
registration decorators; add singledispatch serialization without central type
conditionals.

Examination: plugin registry and instrumentation package tested for metadata,
scope, dispatch, import-time behavior, and decorator composition.

### Unit 10 — Function-oriented design and refactoring

Topics: strategy and command expressed with callables; replacing ceremonial
classes; dispatch tables; registries; dependency injection through functions;
composition; closures versus callable objects; testability; and knowing when a
class remains the clearer model.

Practice: refactor two class-heavy designs and one overly clever functional
design; use behavior tables to remove branching; compare extension and state
management costs.

Examination: open-ended refactoring with behavioral tests and a design memo
defending the chosen function/class boundary.

### Unit 11 — Pythonic value objects and class mechanics

Topics: construction, `__new__` versus `__init__`, alternate constructors,
`classmethod`, `staticmethod`, representation and formatting protocols,
equality/hash consistency, immutability, name mangling, conventions for
non-public attributes, `__slots__`, class attributes, and pattern-matching hooks.

Practice: build an immutable numeric/domain value object through several
revisions; measure slotted memory; preserve invariants across construction and
formatting paths.

Examination: production-quality value type with serialization, formatting,
hashing, matching, boundary tests, and explicit invariant analysis.

### Unit 12 — Custom collections and protocol-driven design

Topics: sequence and collection protocols; iterable versus iterator;
slice-aware `__getitem__`; dynamic attribute access hazards; hashing collection
values; compatible protocols; duck typing; partial protocol implementation; and
the cost of surprising collection semantics.

Practice: implement a generic immutable sequence supporting indexing, negative
indices, slicing, iteration, containment, equality, hashing where valid, and
clear errors.

Examination: hidden protocol conformance suite plus debugging of a collection
that accidentally consumes itself or violates slice expectations.

### Unit 13 — Interfaces, ABCs, and structural protocols

Topics: duck, goose, and static structural typing; ABC subclassing and virtual
registration; abstract methods; mixin behavior in ABCs; runtime-checkable
protocols and their limitations; protocol design and extension; numeric
protocols; fail-fast checks; monkey patching as a constrained technique.

Practice: expose the same extension point as an ABC and as a static protocol;
support a third-party object without inheritance; identify over-wide protocols.

Examination: adapters for heterogeneous providers with both runtime and static
contracts, plus a design comparison based on actual client needs.

### Unit 14 — Inheritance, composition, mixins, and method resolution

Topics: `super`; cooperative initialization; C3 method resolution order;
multiple inheritance; explicit mixins; built-in subclassing traps; composition
versus inheritance; framework inheritance; aggregate classes; fragile base
classes; and designing classes intended for extension.

Practice: manually derive MROs; repair a broken cooperative hierarchy; replace
misused inheritance with composition; create a narrow, behavior-only mixin.

Examination: unfamiliar multiple-inheritance system containing initialization
and dispatch defects, followed by a constrained redesign and rationale.

### Unit 15 — Advanced typing and generic API design

Topics: overloads; `TypedDict`; casts and narrowing; runtime annotation access;
generic classes and functions; bounds and constraints; covariance,
contravariance, and invariance; generic protocols; callback protocols; and
maintaining usable error messages.

Practice: model read-only producers and write-only consumers; find unsound
variance; type structured external data; provide overloads that reflect actual
runtime behavior.

Examination: generic resource pipeline under strict static checking and runtime
substitution tests, with variance reasoning required in writing.

### Unit 16 — Operator overloading without surprises

Topics: unary, arithmetic, reflected, comparison, matrix, and augmented
operators; `NotImplemented`; coercion policy; equality consistency; immutable
versus in-place results; precedence; and deciding not to overload.

Practice: implement and test a small algebraic type against mixed operands;
trace fallback dispatch; repair asymmetric equality and over-eager coercion.

Examination: constrained numeric/domain type with property-based algebraic
checks and an API review focused on unsurprising semantics.

### Unit 17 — Iteration, generators, delegation, and lazy pipelines

Topics: iterable, iterator, and generator distinctions; `iter`; sentinel
iteration; generator execution state; laziness; generator expressions;
`itertools`; reductions; `yield from`; delegation; tree traversal; generator
typing; cleanup; and the historical relationship to generator-based coroutines.

Practice: implement eager then lazy processing; create independent iterators;
stream large input at bounded memory; traverse a tree; compose reusable iterator
stages; debug accidental exhaustion.

Examination: lazy multi-source event pipeline tested for bounded memory,
independent iteration, early termination, exception propagation, and ordering.

### Unit 18 — Context management, exceptions, and structural control flow

Topics: context manager protocol; `contextlib`; generator-based managers;
resource ownership; exception suppression and transformation; cleanup under
partial failure; `match` as structural dispatch; guards and OR patterns;
`else` clauses on loops and `try`; exception groups where supported; and clear
control flow versus cleverness.

Practice: build transactional resource managers; make cleanup idempotent;
implement a small command language with pattern matching; refactor flag-heavy
control flow.

Examination: resource-processing service subjected to nested failures and
structured commands, with leak checks and exception-contract analysis.

### Unit 19 — Concurrency models, the GIL, threads, and processes

Topics: concurrency versus parallelism; latency versus throughput; task and data
parallelism; CPython execution and the GIL without folklore; race conditions;
atomicity assumptions; locks and queues; cancellation; thread lifecycle;
process isolation and serialization; startup methods; and workload-based model
selection.

Practice: measure sequential, threaded, and process versions of CPU- and
I/O-oriented workloads; reproduce races; design message-passing ownership;
profile overhead rather than asserting it.

Examination: select, implement, and defend concurrency models for several
workloads; repair a hanging/racy program; produce reproducible measurements.

### Unit 20 — Futures, executors, and concurrent orchestration

Topics: futures as deferred results; thread and process pools; submission,
mapping, completion order, backpressure, cancellation, exception propagation,
timeouts, progress reporting, bounded concurrency, deterministic testing, and
pool lifecycle.

Practice: build sequential and executor-based download/compute simulations;
handle partial failures; preserve or deliberately discard input order; avoid
unbounded task submission.

Examination: resilient concurrent batch engine tested for bounded resources,
failure isolation, cancellation, ordering contracts, and clean shutdown.

### Unit 21 — Native asynchronous programming

Topics: event loops; native coroutine objects; awaitables, tasks, and futures;
structured task lifetime; cancellation; timeouts; async context managers;
semaphores; asynchronous iterators and generators; async comprehensions;
delegating blocking work; streams; backpressure; and recognizing CPU-bound or
blocking traps.

Practice: trace coroutine scheduling; implement a bounded concurrent client and
a small protocol server using standard-library facilities; inject cancellation
and partial failure; locate a blocking call that freezes the loop.

Examination: asynchronous service/client pair with hidden timing, cancellation,
cleanup, concurrency-limit, and backpressure tests plus a scheduling narrative.

### Unit 22 — Dynamic attributes, properties, and object interception

Topics: attribute lookup; `__getattr__`, `__getattribute__`, and `__setattr__`;
dynamic data wrappers; `__new__`; properties; validation; caching; deletion;
instance/class shadowing; introspection hooks; recursion hazards; and when an
explicit mapping API is preferable.

Practice: wrap nested external records without losing mapping access; evolve a
public attribute into a validated property compatibly; implement invalidation
for a cached computation; debug recursive interception.

Examination: dynamic record layer and validated model subjected to missing,
invalid, shadowed, cached, mutated, and introspected attribute cases.

### Unit 23 — Descriptors and Python's managed-attribute machinery

Topics: descriptor protocol; owner/name binding; `__set_name__`; overriding/data
versus non-overriding descriptors; storage strategies; methods as descriptors;
instance shadowing; deletion; descriptor reuse; typing descriptors; and the
connection among functions, properties, slots, and descriptors.

Practice: implement reusable validated fields; predict lookup precedence;
inspect bound methods; repair descriptor state accidentally shared among fields.

Examination: typed descriptor-backed model framework with inheritance,
independent storage, validation, introspection, and precedence tests.

### Unit 24 — Class creation, hooks, decorators, and metaclasses

Topics: classes as runtime objects; `type`; class factories; class decorators;
`__init_subclass__`; `__set_name__`; import-time versus runtime evaluation;
metaclass selection and conflicts; `__prepare__`; namespace transformation;
registration and validation; and modern alternatives that keep metaclasses an
implementation detail.

Practice: solve the same class-customization problem with a factory, decorator,
subclass hook, and metaclass; compare limitations; trace class creation; remove
an unnecessary metaclass.

Examination: declarative class framework implemented with the least-powerful
adequate mechanism, followed by a code review defending evaluation order,
inheritance behavior, and public API.

### Unit 25 — Engineering fluent Python systems

Topics: package boundaries; `pyproject.toml`; public APIs and exports; dependency
direction; test architecture; fixtures and test doubles; property-based testing
concepts; static analysis; logging; profiling CPU and memory; benchmarking;
documentation; compatibility; deprecation; semantic versioning; and reviewing
library-quality code.

Practice: turn earlier code into an installable package; add unit, integration,
and property-style tests; profile before optimizing; expose a stable API; review
an unfamiliar package and submit a focused maintenance change.

Examination: release-candidate maintenance task combining diagnosis, API
compatibility, tests, typing, profiling evidence, packaging, and documentation.

### Unit 26 — Final capstone and defense

The learner receives an original problem specification, partial external API,
performance envelope, and deliberately incomplete starter repository. The
solution must be a documented, typed, tested, installable multi-module package.
It must substantially use, where appropriate rather than decoratively:

- Protocol-oriented domain and extension design.
- Purposeful data structures and explicit text/binary boundaries.
- Iteration or lazy streaming.
- Managed resources.
- One justified concurrency model.
- At least one advanced class/data-model facility.
- Diagnostics, logging, tests, and measurable performance work.

Assessment stages:

1. Written design proposal and rejected alternatives.
2. Implementation milestone with visible tests.
3. Hidden correctness and robustness suite.
4. Static typing and packaging validation.
5. Profiling/benchmark task followed by a justified optimization.
6. Maintenance change introduced after the initial design.
7. Debugging practical on a fault injected into unfamiliar code.
8. Final code review and oral/written defense.

The capstone fails if it merely passes happy-path tests. Passing requires sound
behavior at boundaries, readable architecture, accurate explanations, and the
ability to modify the system after initial completion.

## 6. Cumulative project spine

To prevent isolated puzzle competence, units contribute to four evolving code
bases. They are revisited after enough time has passed that earlier work is no
longer held in short-term memory.

1. **Record stream:** Unicode/binary ingestion, records, mappings, lazy
   iteration, concurrency, and asynchronous sources.
2. **Extension kernel:** callables, decorators, protocols, typing, descriptors,
   and class-creation hooks.
3. **Domain algebra:** value objects, collections, hashing, operators, copying,
   and serialization.
4. **Task runtime:** context management, futures, cancellation, processes,
   async iteration, logging, and failure handling.

Maintenance tasks intentionally require reading one's older code, preserving
compatibility, interpreting tests, and improving design without full rewrites.

## 7. Examination and evidence policy

Each unit's ledger evidence should include:

- Objective-answer record and score.
- Fresh practical workspace artifact hashes.
- Visible and hidden test outcomes.
- Type-check, lint, format, coverage, performance, or memory results when the
  unit claims those properties.
- Hint count for practice and confirmation that the examination used none.
- Curriculum and assessment versions.
- Short explanation/design response and reviewer identity.
- Duration as diagnostic context, never as the sole mastery criterion.

At least every fourth examination is explicitly cumulative. Unit 6 retests
Units 1–5; Unit 10 retests 7–9; Unit 16 retests class/protocol/typing work; Unit
21 combines iteration, resource management, typing, and concurrency; Unit 25 is
a whole-course engineering rehearsal.

Automated tests verify behavior, not design quality or understanding. A pass
therefore combines machine-verifiable behavior with rubric-based explanation.
AI may apply a stored rubric and produce feedback, but high-stakes capstone
claims should retain human-review fields and must never be based on an AI's
unstructured approval alone.

## 8. Review policy

Reviews do not alter the linear unit order, but they interleave retrieval from
passed units:

- Next-session retrieval: concepts and one short code prediction.
- One-week reconstruction: implement a small facility from an empty file.
- One-month transfer: use the idea in a different domain or repair unfamiliar
  code.
- Cumulative examinations: mandatory integration evidence.

High-confidence wrong answers receive priority because they reveal
miscalibration. Reviews favor generation, debugging, and explanation over
recognition-only flashcards.

## 9. Content-authoring rules

When lessons are generated later, the author must:

- Follow `learning/CURRICULUM-SPEC.md` and pass mechanical validation.
- Write original explanations and examples; do not reproduce *Fluent Python* or
  any other source's prose, distinctive examples, or exercises.
- Tie every lesson objective to practice and examination evidence.
- Build complete starter projects using normal Python packaging conventions.
- Keep tests deterministic and offline unless network behavior is the explicit
  subject and a local test server is provided.
- Include erroneous code for diagnosis, not only blank implementations.
- Test boundary cases, invariants, cleanup, and failure behavior.
- Avoid style trivia unless it changes correctness, interoperability, or
  maintainability.
- Prefer standard-library foundations; introduce third-party tools only when
  they serve engineering verification rather than replace the concept taught.
- Ensure solutions cannot pass by hard-coding visible examples.
- Keep private solution and hidden-test material out of learner workspaces.

## 10. Proposed authoring order

Content should not be generated for all 27 units in one pass. Use this order:

1. Fully author and pilot Unit 0.
2. Revise the curriculum contract based on actual cockpit and examination use.
3. Author Units 1–3 and their first cumulative maintenance exercise.
4. Validate difficulty, evidence quality, and workspace ergonomics.
5. Continue in blocks of three or four units, always including cumulative work.
6. Design the final capstone before authoring Units 19–25 so advanced exercises
   deliberately prepare its required capabilities.

This sequencing makes the curriculum test its own infrastructure early instead
of producing hundreds of assets against an unproven assessment workflow.

## 11. Sources used for scope verification

- O'Reilly's official *Fluent Python, 2nd Edition* page and table of contents:
  https://www.oreilly.com/library/view/fluent-python-2nd/9781492056348/
- Official companion site: https://www.fluentpython.com/
- Author's official second-edition example repository:
  https://github.com/fluentpython/example-code-2e
