# scripts/

PowerShell 5.1 scripts. They fall into two groups:

| Script | Group | Used by | Purpose |
| --- | --- | --- | --- |
| `win32.ps1` | Library backend | `utilities/win32.nu` | Screenshot, menu click, dialog list/accept, window list/focus/post, mouse click. |
| `process.ps1` | Library backend | `utilities/process.nu` | Enumerate processes with command line and start time from `Win32_Process`. |
| `make-fixtures.ps1` | Project tooling | Developers / CI | Regenerate the binary fixtures in `tests/fixtures/`. |
| `check.ps1` | Project tooling | Developers before a push | Run tests, examples, catalogue, syntax, name, sample, fixture and clean-tree checks. |

The two **backends** are implementation details: Nushell commands invoke them,
parse their JSON/`OK` output, and never expose the flags directly except through
the documented `aux-*` commands. Do not call them by hand as a public API.
The two **project tools** are for working on this repository and are never
loaded by the library.

All four must stay compatible with Windows PowerShell 5.1 (`powershell.exe`),
which is what the Nushell wrappers invoke.

## make-fixtures.ps1

Regenerates every fixture the tests copy from:

| File | Content |
| --- | --- |
| `pot.png` | 4×4 solid PNG, ARGB `255,40,90,160` |
| `odd.png` | 3×2 solid PNG, same colour |
| `hero.png` | 8×8 solid PNG, same colour |
| `empty.png` | zero bytes |
| `notpng.png` | ASCII `this is not a png` + LF |
| `ihdronly.png` | 33-byte PNG signature + IHDR only (no IDAT/IEND) |
| `Bad Name.PSD` | ASCII `not an asset` + LF (name tests publishing rules) |

The PNGs are drawn with `System.Drawing` (GDI+) and encoded by its PNG
encoder. Missing files are created; files whose bytes already match are left
untouched, so the script is idempotent.

```powershell
# write only the files that differ (default: <repo>\tests\fixtures)
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\make-fixtures.ps1

# compare without writing; exits 1 on any missing or changed fixture
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\make-fixtures.ps1 -Verify

# regenerate somewhere else
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\make-fixtures.ps1 -Directory C:\tmp\fixtures
```

The current committed bytes were produced with GDI+ on this Windows build and
`-Verify` reports all seven as identical. GDI+'s encoder is not guaranteed to be
bit-identical across Windows/GDI+ versions: if a future regeneration changes
the PNGs, check whether that is an encoder difference before accepting it.
Text fixtures are written as UTF-8 without BOM with an explicit LF and do not
depend on the encoder.

## check.ps1

The pre-push gate. From the repository root it runs eight sections in order:

| # | Section | What it actually runs | Passes when |
| --- | --- | --- | --- |
| 1 | `tests` | `nu tests\run-tests.nu` | exit 0; detail is the suite's summary line |
| 2 | `examples` | `nu examples\run-all.nu` | exit 0; detail is the `N examples + coverage` line |
| 3 | `catalogue` | `aux-catalog-check` (`INDEX.md` vs loaded commands) | 0 findings |
| 4 | `syntax` | `aux-nu-check` over `mod.nu`, `utilities\*.nu`, `tests\*.nu`, `examples\*.nu`, `snippets\*.nu` and `templates\*.nu` (except `templates/test.nu`, a placeholder whose `use` names a module that does not exist yet) | no `Error` diagnostics; detail is `N errors in M file(s)` |
| 5 | `names` | `aux-name-check` over `snippets\*.nu`, `examples\*.nu`, `docs\*.md`, `SKILL.md`, `AGENTS.md`, `README.md` | no unknown `aux-` names; detail is `checked N, unknown K` |
| 6 | `samples` | `aux-doc-samples` over `docs\*.md`, `SKILL.md`, `README.md`, `AGENTS.md` | no `fail` status; detail is `N sample(s), K failed, S skipped`. Reports `SKIP (aux-doc-samples not yet built)` if the command is absent. `snippets\*.md` and `templates\*.md` are deliberately not gated yet: `snippets\README.md` blocks 4-5 fail (`aux-name-check` not found), `templates\doc-section.md` block 1 fails (`aux-format-bytes` not found), and `templates\WALKTHROUGH.md` block 14 times out; `check.ps1` carries the one-line change, commented out, for when those pass |
| 7 | `fixtures` | `scripts\make-fixtures.ps1 -Verify` against `tests\fixtures` | every fixture matches; detail is `7/7 fixtures match` |
| 8 | `working tree` | `git status --porcelain` (captured through the same `Invoke-Native` helper as the other sections; stderr is discarded so a git warning cannot crash the run or be read as a path) | no uncommitted paths; detail is `clean` or `N uncommitted path(s)` |

Every section reports what it ran, and a failing section prints `first: ...`
with its first real diagnostic (a `FAIL` line, finding, unknown name, bad
fixture or path) inline, before the captured tail. It stops at the first hard
failure; the remaining sections are reported as `SKIP` (blocked by the failed
one) instead of running. Output is captured, so passing sections print one
line and only a failing section's tail is shown. A compact
`section | result | detail | time` table is printed before exiting. The exit
code is 0 only when every section passed.

```powershell
# full gate, immediately before `git push`
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\check.ps1

# partial run while iterating (about 20 s instead of 75 s)
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\check.ps1 -SkipExamples -AllowDirty

# machine-readable summary (nothing else on stdout)
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\check.ps1 -Json
```

| Switch | Effect |
| --- | --- |
| `-SkipExamples` | Skip section 2 (the ~30 s example run). |
| `-SkipChecks` | Skip sections 4-6 (syntax, names, samples). |
| `-SkipFixtures` | Skip section 7 (fixture verification). |
| `-AllowDirty` | Report uncommitted paths but pass section 8. |
| `-Tier headless` | Clear `AUX_UI_TESTS` so the gate cannot drive a desktop, and tag the JSON with `"tier": "headless"`. Used by CI; everything else is identical because the UI assertions are opt-in. |
| `-Json` | Emit only `{sections: [{name, result, detail, ms}], ok, tier}` on stdout; progress lines and the table are suppressed. `ms` is the wall-clock duration (whole milliseconds, `-1` for a section that did not run). Exit codes are unchanged. |

```powershell
# parse the JSON (nu needs --stdin when the JSON arrives through a pipe)
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\check.ps1 -Json -SkipExamples |
    nu --stdin -c 'from json | get sections | where result != "PASS"'
```

A section skipped by a switch is `SKIP` and does not fail the run. It is
intentionally strict: run the full form after committing, immediately before
`git push`. A new file that is not yet committed makes it fail by design.
It never stages, commits, or pushes anything.

## Hazards and invariants

Things that broke, or nearly broke, and must not regress:

- **Both backends set `$ErrorActionPreference = 'Stop'`.** A non-terminating
  error otherwise yields no rows and the script prints `[]`, so the caller
  reads "no processes" or "no windows" instead of an error. `process.ps1`
  additionally catches the failure and writes one line to stderr before
  `exit 1`, because the Nushell wrapper only reads the first stderr line.
- **An explicit `-Path`/`-Item` beats `AUX_PATH`/`AUX_ITEM`.** Those variables
  are a transport for non-ASCII argv, but there is no way to clear them from
  the Nushell side, so treating them as unconditional overrides lets a stale
  ambient value silently redirect a screenshot or a menu click. The script
  only reads the variable when the parameter is empty.
- **No unused P/Invokes.** A declared-but-never-called entry point stays
  compiled into every `Add-Type` and hides whether a call site was removed by
  accident. (`GetDlgItem` was one; it is gone.)
- **DPI caveat for `aux-mouse-click`.** Coordinates are logical 96-dpi screen
  pixels, but `SetCursorPos` and `WindowFromPoint` use physical pixels inside a
  DPI-aware process. On a scaled display the click and the window reported in
  `target` can therefore disagree; compare against `aux-window-list` rather
  than trusting the reported target alone.

## CI

`scripts/check.ps1` runs this gate on `windows-latest`, on every push and pull
request. It installs Nushell from the official release archive (no third-party
action), then runs:

```powershell
./scripts/check.ps1 -Tier headless
```

Human output, not `-Json`: a CI log is read by a person when it fails, and the
table plus the captured first failure is what makes the failure diagnosable.
`-Json` stays available for tooling that wants to parse the result.

Why it can run on a bare runner: every fixture is self-owned (the port test
binds its own listener, the asset test generates its own files), and desktop
input is opt-in behind `AUX_UI_TESTS`, which `-Tier headless` clears. The UI
assertions therefore skip rather than clicking a desktop that is not there.

What CI cannot cover: `templates/make-fixtures` needs GDI+ (present on a Windows
runner, absent on a container image), and the genuinely desktop-bound behaviour —
window enumeration, menu clicks, focus — is only exercised locally with
`AUX_UI_TESTS=1`. A green run means "green from a clean checkout", not "the
desktop half was tested".
