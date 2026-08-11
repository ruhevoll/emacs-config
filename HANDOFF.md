# Handoff: Emacs config rebuild

Written by **Grok** (xAI) for **Claude** (or whoever picks this up next).
This is `dsch`'s personal Emacs config (`~/.emacs.d`) — modular,
Anthropic/Claude-styled, heavily custom in dashboard / calendar / weather
/ radar. Read this whole file before editing those four modules.

**Nothing is committed to git unless the user asks.** Don't commit without
being asked. Backup cruft and stale `elpa/` packages are still present —
don't clean unless asked.

---

## After pulling on a new machine

- Run **`M-x my/treesit-install-grammars`** once (`init-treesit.el`). The
  compiled `.so` grammars in `tree-sitter/` are machine/arch-specific and
  gitignored, so `python-ts-mode`/`c-ts-mode`/`c++-ts-mode`/`rust-ts-mode`
  will error on file open until this has been run.

---

## Environment constraints (load-bearing)

- **This sandbox has no graphical display.** `svg-lib-tag`, `svg-image` sizing
  via `image-size` with pixel specs, and anything needing a live window
  system frame can error with `"Window system frame should be used"` in
  `emacs --batch`.
- **You cannot visually verify rendering here** — only structure, data, and
  logic. Pattern used throughout:
  - Stub SVG/`svg-lib` with `cl-letf` → plain propertized strings
  - Or force the ASCII fallback path (`display-graphic-p` → nil)
  - Assert buffer structure, string-widths, counts, JSON parses
- **Every visual claim was verified by user screenshot**, not by you.
  Batch green ≠ looks right. Ask for a screenshot before calling layout
  work "done."
- User regularly sends PNGs of the full Emacs frame (not cropped). Treat
  those as ground truth.
- `package-selected-packages` in `custom.el` is the source of truth for
  installs. `elpa/` has stale packages deliberately unused (`dashboard`,
  `calfw`, `calfw-org`, `ef-themes`, etc.) — **do not re-add them.**

---

## Aesthetic direction (keep it consistent)

**"Anthropic/Claude-inspired":** warm, not clinical.

Themes: `themes/anthropic-{dark,light}-theme.el` — full hand-authored
`deftheme`s. Palette is a `let*` at the top of each file.

| Role | Dark | Light |
|------|------|-------|
| Background | `#262624` charcoal | `#F0EEE6` cream |
| Accent | `#D97757` terracotta | `#C15F3C` rust |
| Supporting | sage green, dusty blue, ochre, soft purple | same family |

Visual language reused everywhere:
- **Pills**: `svg-lib-tag` via `my/dash--pill` / `my/dash--pill-string`
  (`init-dashboard.el`). Solid = `dashboard-pill` face; outline =
  `dashboard-navigator`.
- **Box-drawn cards**: `╭─╮ │ │ ╰─╯` — exact-width strings only; never
  let content overflow and wrap.
- **Colored state tags**: TODO red / NEXT blue / WAITING yellow / DONE
  green — themed faces, reused in dashboard + calendar.
- **No emoji.** Terracotta accent sparingly.
- **Nerd-icons** OK where width is handled carefully (see bugs below).

---

## Module map

Loader: thin `init.el` + `early-init.el`. Modules under `lisp/`:

| Module | Role | Density |
|--------|------|---------|
| `init-packages.el` | package.el / use-package | low |
| `init-ui.el` | Anthropic theme, doom-modeline, fonts, `my/toggle-anthropic-theme` | low |
| `init-evil.el` | evil | low |
| `init-completion.el` | corfu/eglot/embark | low |
| `init-projects.el` | projectile/magit/avy | low |
| `init-org.el` | org core, TODO workflow, **LaTeX preview fixes** | medium |
| `init-org-roam.el`, `init-citar.el`, `init-journal.el`, `init-drill.el` | mostly untouched | low |
| `init-agenda.el` | org-super-agenda; calfw removed | low |
| `init-latex.el` | AUCTeX + auctex-latexmk | low |
| `init-pdf.el` | untouched | low |
| `init-dashboard.el` | **custom startup** (clock, pills, cards, weather summary) | high |
| `init-calendar.el` | **custom week-view** (Teams-style grid) | high |
| `init-weather.el` | **custom weekly forecast** (NWS API, cards, sparklines) | high |
| `init-radar.el` | **radar desk** (SVG vector map + alerts + reflectivity) | **highest** |
| `init-navigation.el` | vertico/orderless/marginalia/consult/embark-consult, eldoc-box | low |
| `init-git.el` | magit (moved from init-projects.el), forge, diff-hl, blamer, browse-at-remote | low |
| `init-workspace.el` | treemacs (+nerd-icons/projectile/evil), imenu-list, perspective, popper, ace-window | low |
| `init-treesit.el` | major-mode-remap-alist → `-ts-mode`, grammar installer, rainbow-delimiters, indent-bars | low |
| `init-rust.el` | rust-ts-mode + eglot + rustfmt + cargo build/test/run | low |
| `init-debug.el` | dape (DAP client), bound on `eglot-mode-map` | low |
| `init-terminal.el` | vterm, project-rooted | low |
| `init-keys.el` | which-key + leader labels | low |

### Keybindings (normal / leader)

| Key | Action |
|-----|--------|
| `SPC d` | dashboard |
| `SPC o c` | calendar |
| `SPC o w` | weather |
| `SPC o r` | radar desk |
| `SPC o a` | agenda |
| `SPC t t` | toggle Anthropic dark/light |
| `SPC g g/n/p/s/u/b/o/f` | magit / hunk next / hunk prev / stage hunk / revert hunk / toggle blame / open at remote / forge |
| `SPC p f/s/b/p/k/t` | find file / ripgrep / project buffers / switch project / kill project buffers / file tree |
| `SPC b b/k/i/o` | switch buffer / kill buffer / imenu / outline sidebar |
| `SPC w w/n/p/k/t/c` | workspace switch / next / prev / kill / toggle panel / cycle panels |
| `SPC o t` | vterm (project root) |
| `M-o` | ace-window (jump to any window) |
| `SPC l ...` | per-major-mode language menu (eglot: r/a/f/d + dape: B/D/c/n/i/o/q on `eglot-mode-map`; cpp adds `g`; rust adds `b/t/R`; LaTeX has its own p/b/c/v/k) |

Dashboard quick-action pills also open Agenda / Calendar / Weather / Radar / Capture / Notes / Config.

### IDE build-out (Claude session, 2026-08-09)

Four tracks added in one pass, all approved up front by the user: minibuffer
completion (vertico stack), navigation/workspace (treemacs/perspective/
popper/ace-window/imenu-list), git+GitHub (diff-hl/blamer/browse-at-remote/
forge), and debugger/terminal/tree-sitter (dape/vterm, `-ts-mode` migration,
rust support). Plan lives at `~/.claude/plans/lexical-booping-donut.md` if
the full rationale is needed again.

**Tree-sitter migration was the risky part, done deliberately as a full
switch, not dual-wiring:** `python-mode`/`c-mode`/`c++-mode` are remapped to
their `-ts-mode` siblings via `major-mode-remap-alist` (Emacs 29+). Those are
*separate* major modes (not derived from the originals), so every hook/
keymap in `init-completion.el`/`init-python.el`/`init-cpp.el` had to move to
the `-ts-mode` symbol — confirmed by direct `lookup-key`/hook-list inspection
in a real batch load, not just "it byte-compiled." `init-prog.el`'s shared
`<leader>l` menu needed **no change** since it binds on `eglot-mode-map`
(the generic eglot minor-mode keymap), not a major-mode map.

**Grammars are not installed yet** — `M-x my/treesit-install-grammars`
(init-treesit.el) has to be run once, interactively, by the user. Until
then, opening a `.py`/`.c`/`.cpp`/`.rs` file will hit a treesit-load error.

**Known upstream bug, not ours:** the current MELPA `forge` snapshot
(`20260731.2255`) fails to byte-compile on this Emacs 30.2 with `forge--pull
is already defined as something else than a generic function` — reproduced
in complete isolation (`package-install 'forge` with nothing else loaded),
so it's a real regression in that forge build, not something introduced
here. `use-package`'s own `:catch` swallows it cleanly; nothing else in the
config is affected, magit-status still works fine. Don't try to "fix" this
by patching forge's source — just retry `package-install 'forge` after a
newer MELPA snapshot lands, or pin an older commit if the user wants Forge
working sooner.

**Still needs, outside this config entirely:**
- GitHub token in `~/.authinfo`(`.gpg`) for forge (once the upstream bug
  clears): `machine api.github.com login <username>^forge password <token>`.
- `M-x my/treesit-install-grammars` (one-time grammar compile; `gcc`+`git`
  confirmed present).
- `M-x nerd-icons-install-fonts` if treemacs/consult icons show as tofu.
- `codelldb` is not installed — Rust/C++ debugging via dape currently uses
  `gdb`. Fine, but rougher than lldb for Rust; install `codelldb` later if
  that matters.

**Follow-up in the same session (after the user asked about copilot
integration and C++ disassembly):**
- `SPC l G` (init-cpp.el, `my/cpp-debug-gdb-mi`) -- Emacs's built-in
  `gdb-mi` many-windows UI (registers/memory/disassembly), since `dape`
  is source-level only. `gdb-many-windows` is `setq`'d, not let-bound --
  its window layout applies asynchronously after GDB connects, well
  after a `let' would already have unwound.
- `SPC o A' / `SPC o B` (init-terminal.el, `my/agent-open` /
  `my/agent-toggle-backend`) -- project-rooted vterm with `vterm-shell`
  pointed at the real `claude'/`codex' CLI (both already on PATH)
  instead of $SHELL. Deliberately just a terminal, not a bespoke chat
  buffer -- the agent CLI already is the UI. Backend toggle mirrors
  Tars's `my/tutor-toggle-backend` (init-tutor.el).

**Not yet verified with a live frame** (this was all batch-mode structural
verification — hook lists, keymaps, `major-mode-remap-alist`, evil
keybinding lookups all confirmed via direct inspection, not visually):
treemacs/diff-hl/blamer/rainbow-delimiters/indent-bars theming, popper panel
behavior, perspective workspace switching, vterm, and dape's actual
breakpoint/step UX. Ask for a screenshot before calling any of the visual
polish "done," same rule as everywhere else in this file.

---

## What was built / changed in the Grok session (most recent)

### 1. Calendar semi-overhaul (`init-calendar.el`)

**Problems from screenshot (`calendar.png`):**
- Current-time line jammed under 21:00 (hours past 21 not shown)
- Grid small vs full frame (day-width capped at 24; 1-line slots)
- Add-event was a clunky y-or-n / free-type chain

**Fixes:**
- Hour range: pad for "now" (`now-hour+2`) **and** expand for timed events
- Horizontal: removed max day-width cap; fills `window-body-width`
- Vertical: multi-line slots (`my/cal-slot-height`, up to 4) from window height
- Debounced resize re-render via `window-size-change-functions`
- Add-event: title → date → start (blank=all-day) → duration menu → description → location → repeat; writes LOCATION property + body under `todo.org` → `* Tasks`

**Still true:** `evil-define-key` on `my/cal-mode-map` (not bare `define-key`). `:align-to` centering, not baked spaces.

### 2. Weather forecast (`init-weather.el`) — new module (~1.6k lines)

Replaces wttr.in one-liner with full NWS stack:
1. `/points/{lat},{lon}` → grid URLs + place name  
2. `/forecast` → day/night periods → week cards  
3. `/forecast/hourly` → temp / humidity / wind / PoP series  
4. Gridpoint raw → QPF / snow / ice / weather-type  

**Default location:** Stony Brook, NY (`my/wx-latitude` / `my/wx-longitude`).

**UI evolution (important):**
- Week cards with nerd-icons for conditions
- **Icon width bug (recurring theme):** nerd-icons report `string-width` 1 but paint ~2 columns. Putting `icon + " Storms"` inside box cells **shifted every card border**.  
  **Working fix:** `my/wx--nerd-icon-slot` — buffer is `[icon][pad-char]` (string-width 2); pad has `(space :width (PIXELS))` so paint width = exactly 2 columns. Icon alone on one row; label on the next. Never concatenate icon+text in a fixed-width cell without this packing.
- Hourly charts: multi-row bar panels with spaces between hours; title `·` range on same line
- Official discussion **on by default**; `d` toggles
- Units toggle `u` (imperial/metric)

Dashboard footer uses `my/wx-summary-string`; weather owns its own refresh timer.

### 3. Radar desk (`init-radar.el`) — new module (~1.5k lines)

**Not GIF embeds.** User explicitly wanted own rendering of data.

**Data:**
- Alerts: `https://api.weather.gov/alerts/active?status=actual&message_type=alert,update`
- Storm signatures from alert `parameters`: `maxHailSize`, `tornadoDetection`, `flashFloodDetection`, `maxWindGust`, `eventMotionDescription`, etc.
- Basemap GeoJSON (cached under `radar-geo/`):
  - `us-states.json` — PublicaMundi US states (Douglas–Peucker simplified; more points for TX/CA/MI/FL)
  - `ny-counties.json` — NY counties from Plotly/Census FIPS extract
  - `long-island.json` — Nassau, Suffolk, Queens, Kings, Bronx, New York, Richmond
- Reflectivity: Iowa State IEM WMS NEXRAD N0Q PNG is **downloaded and sampled** (Pillow), then **recolored** and painted as our SVG rects — not `insert-image` of their chrome

**SVG map layers (order):**
1. Water canvas  
2. Base reflectivity heat (soft opacity)  
3. Land fill, then **hairline borders** (0.45 stroke, second pass)  
4. Storm/severe alert polygons (translucent severity fills)  
5. City dots + labels  

**Modes:** `1` CONUS · `2` New York · `3` Long Island (default)

**UI polish (latest pass, screenshot `radar1.png`):**
- Warnings list was dumping 100+ rows → capped (`my/radar--list-limit` 10, `my/radar--sig-limit` 6) with sliding window that follows `j`/`k`
- Detail discussion **collapsed by default**; `d` expands
- Map-only storm polygons (heat advisories no longer paint huge orange washes)
- Colored `●` severity dots in lists instead of letter glyphs
- Compact mode bar `[CONUS]  [New York]  [Long Island]`

**Keys:** `R` radar layer · `a` advisories · `d` discussion · `G` rebuild geo · `r`/`g` refresh · `q` quit

**TTY/batch:** falls back to character-grid basemap (`my/radar--build-map`) when `display-graphic-p` is nil.

---

## Bugs found and fixed — do not reintroduce

### 1. `define-key` vs `evil-define-key` in custom major modes
`my/dash-mode`, `my/cal-mode`, `my/wx-mode`, `my/radar-mode` are
`special-mode` derivatives in **evil normal state**. Vanilla evil claims
`n`/`p`/`t`/`a`/`g` with higher precedence than a plain major-mode map.
**Always use** `(evil-define-key '(normal motion) mode-map ...)`.
Verify with `(key-binding (kbd "x"))` in the live buffer.

### 2. Process filters must not rebuild buffers directly
Weather/radar/dashboard async curls: update cache in sentinel/filter,
then `(run-at-time 0 nil #'rebuild-fn)`. Never call erase+rebuild from
the filter itself (reentrancy garbles the buffer).

### 3. Image `display` property must update as one atomic span
Dashboard clock: use `next-single-property-change` and replace the whole
span. Partial updates split the image into two.

### 4. Width of icon/image content ≠ character count
Use `string-pixel-width` / `frame-char-width` (`my/dash--pixel-cols`) for
pills. For nerd-icons in **fixed box cells**, use the
`my/wx--nerd-icon-slot` pattern (buffer width + pixel pad), not guesswork.

### 5. Centering: `:align-to`, not baked spaces
`line-prefix` with `(space :align-to (- center N))` for dashboard/calendar.
Radar map uses left gutter / SVG instead — centering + variable-width
glyphs made box borders zigzag.

### 6. `truncate-string-to-width` with a padding char before centering
Passing a padding character **right-pads to full width first**, so a later
center-pad sees zero free columns and everything looks left-glued.
Truncate **without** padding, then center with spaces.

### 7. Time bucketing: `floor`, not `round`
Calendar slot index; same lesson if you add other time grids.

### 8. Current-time / hour range must include "now" with padding
`my/cal--compute-hour-range`: default 7–21, then widen for events and for
now with at least ~2 hours exclusive end so 21:54 still shows 22:00 labels
and the now-line isn't jammed on the bottom edge.

### 9. `custom-theme-set-faces` does not create faces — `defface` does
Every custom face needs `defface` in the module; themes only override
colors. Invalid face → hard error (e.g. `hl-line` missing in batch when
carelessly used as a color source — guard with `facep`).

### 10. Org LaTeX preview (init-org.el) — don't touch lightly
- Preview cache dir scoped to PID (DPI not in cache key)
- Scale from buffer-local `text-scale-mode-amount`, not a global defvar
- Force refresh: `'(64)` then `'(16)`, not clear-only

### 11. AUCTeX: `auctex-latexmk` must be installed; command is `"LatexMk"`

### 12. Native-comp warning popups
`native-comp-async-report-warnings-errors nil` in `early-init.el` — cosmetic.

### 13. Vector basemap simplification
Stride-based thinning wrecked Texas (and friends). Prefer Douglas–Peucker
with higher point budgets for large states. Rebuild: `G` in radar or
`M-x my/radar-fetch-geo`. Source for states:
`https://raw.githubusercontent.com/PublicaMundi/MappingAPI/master/data/geojson/us-states.json`
Counties:
`https://raw.githubusercontent.com/plotly/datasets/master/geojson-counties-fips.json`
(filter FIPS `36*`).

### 14. NWS API does not serve radar display grids
Official FAQ: no reflectivity from `api.weather.gov` itself. We sample
IEM NEXRAD WMS PNGs and re-paint. Do not "fix" by embedding Ridge GIFs
unless the user asks — they rejected that path.

---

## Testing methodology (keep doing this)

1. `emacs -Q --batch --eval "(check-parens)"` on changed files  
2. `emacs --batch -l early-init.el -l init.el --eval "..."` full load  
3. Pure logic against synthetic + real org / live NWS JSON  
4. Stub frame/SVG APIs; assert structure  
5. **Reproduce on purpose** before fixing when the bug is unclear  
6. User screenshots for layout  

External deps for radar heat: `curl`, `python3` + **Pillow** (`PIL`).

---

## Known gaps / open polish

### Radar (actively evolving)
- Texas / complex state borders still imperfect at PublicaMundi resolution;
  user noticed Texas looking off — DP helped; higher-res TIGER/cartographic
  boundaries would help more if still wrong after the latest rebuild
- Huge empty right margin on ultrawide frames (map left-biased)
- Reflectivity can look empty when the region is dry — expected
- Character-grid fallback still uses thick `█` borders (SVG path is the product)
- No coastline-only layer separate from political borders
- No animation / loop of reflectivity frames

### Weather
- No multi-day forecast icons on the **calendar** day headers (deliberately
  skipped earlier; still open if user wants)
- Card nerd-icons depend on fonts: `M-x nerd-icons-install-fonts` if tofu

### Calendar
- Event edit from grid not built (add only)
- Click-to-create at day/time not built
- Overlapping events: first placed wins

### General
- `nerd-icons` / `all-the-icons` fonts: one-time manual install  
- Repo uncommitted; cruft files left alone  
- No pixel-perfect verification in CI/sandbox  

---

## Files / dirs to know

```
~/.emacs.d/
  init.el              thin loader
  early-init.el        frame chrome, silence native-comp popups
  custom.el            package-selected-packages, user customizations
  themes/anthropic-{dark,light}-theme.el
  lisp/init-*.el       modules (radar & weather are the beasts)
  radar-geo/           us-states.json, ny-counties.json, long-island.json
  HANDOFF.md           this file
  *.png                user screenshots (calendar, weather, radar1, …)
```

---

## Suggested next steps (if user continues)

1. Confirm radar UI polish with a new screenshot (list height, Texas, heat)  
2. If Texas still wrong → higher-res state boundaries (Census cb_20m)  
3. Calendar: click-slot create / edit existing events  
4. Weather: optional calendar day-header icons  
5. Radar: optional SVG export, coastlines, or reflectivity animation  
6. Git init / first curated commit **only if asked**

---

## Tone / working style that worked with this user

- Ambitious, custom, hand-rolled — not package wrappers  
- Screenshots drive layout iteration; batch tests are necessary but not
  sufficient  
- User will say when something "pops" or "shifts" — usually width/display
  property issues  
- Prefer reusing dashboard primitives and theme faces  
- When they say "push it" / "go crazy", SVG + real data paths are welcome;
  when they say "no GIFs", sample and re-render instead of embedding  

Good luck. The densest bugs live in **width math**, **evil keymaps**, and
**async rebuild reentrancy**. The densest code lives in
`init-weather.el` and `init-radar.el`.
)
