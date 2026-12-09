# Architecture

How the library is put together, why it is shaped this way, and where a change belongs. For the command list see `INDEX.md`; for per-command usage see `AGENTS.md`.

## Module map

The library is 49 commands in 20 module files under `utilities/` — 19 working groups plus `example.nu` (the `aux-hello` smoke test kept as a template reference). Each file is a Nushell module and `export use`s its commands.

| Module | Commands | Owns | Windows-only |
| --- | --- | --- | --- |
| `asset.nu` | 1 | Asset linting: naming, extensions, size budget, PNG dimensions. | no |
| `catalog.nu` | 2 | Parsing `INDEX.md` into records and intent/keyword search. | no |
| `catalog-check.nu` | 1 | Comparing `INDEX.md` against the live, loaded commands. | no |
| `deps.nu` | 2 | External-tool resolution report and numeric version comparison. | no (OS-aware) |
| `dev-env.nu` | 3 | PATH prepending, Rust/MSYS2 environment, the UCRT bin path. | partly (`aux-rust-path` is MSYS2/Windows) |
| `doccheck.nu` | 1 | Extracting and running the fenced `nu` samples in Markdown docs. | no |
| `example.nu` | 1 | `aux-hello` smoke test. | no |
| `git.nu` | 4 | Repo root, branch, porcelain status, recent log. | no (needs `git`) |
| `log.nu` | 2 | Parsing build/engine logs; error-only filtering. | no |
| `namecheck.nu` | 1 | Scanning `.nu` files and `.md` fences for `aux-` names the catalogue lacks. | no |
| `nucheck.nu` | 1 | Syntax diagnostics from `nu --ide-check`, as records. | no |
| `port.nu` | 2 | Port lookup and polling via `netstat.exe`. | yes |
| `process.nu` | 6 | Process tree/find, native stop via `taskkill.exe`, WebView2 count. | yes |
| `project.nu` | 2 | Project-root discovery and tool availability. | no |
| `ps.nu` | 1 | Running a `.ps1` file through the System32-resolved interpreter. | yes |
| `run.nu` | 2 | Running an argv list, capturing streams/exit/duration, timing closures. | no |
| `shot.nu` | 2 | Screenshot diff (`magick`) and golden-image promotion. | no |
| `search.nu` | 3 | Regex grep with line numbers, count, anchored excerpts. | no |
| `text.nu` | 4 | Line endings, line extraction, whitespace, verified backups. | no |
| `win32.nu` | 8 | Windows enumeration, focus, screenshots, menus, dialogs, messages, mouse. | yes |

`utilities/internal.nu` is not a module you import for commands. It holds private helpers (`ps-exe`, `win-exe`, `open-text`, `copy-verified`, `glob-root`, `escape-glob`, `prune-dirs`) and is imported explicitly by the modules that need it.

## Load path

```
mod.nu                       export use utilities *
└── utilities/mod.nu         export use asset.nu *, catalog.nu *, ...
    ├── utilities/*.nu       export def aux-...
    │   └── use internal.nu [helper]
    └── utilities/internal.nu   (private, never re-exported)
```

`mod.nu` is a one-line re-export. `utilities/mod.nu` is the aggregator: every new module must be registered there or the invariants test fails. `internal.nu` is deliberately absent from the aggregator, so a `use ... *` cannot leak a non-`aux-` helper into the caller's namespace.

## Safety conventions

These are the rules that make the commands safe to call from an agent. They exist because the audit found that the dangerous bugs were successes, not crashes (`docs/audit-2026-12.md`).

- **`aux-` prefix.** Every public export is prefixed so a glob import cannot shadow a Nushell builtin. The invariants test enforces it.
- **Records, not prose.** Commands return structured records (`{file, line, text}`, `{pid, ppid, name}`, `{action, target, planned, sent}`), so callers filter rather than parse. Errors raise; results are data.
- **Raise, don't lie.** A command that cannot do its job raises instead of returning an empty/`false`/`OK` result. `aux-port-check` raises when `netstat` itself fails; `aux-shot-diff` raises when the comparison fails (ImageMagick exit 1 means "images differ", which is a result); a screenshot failure is not `OK`.
- **`copy-verified`, never bare `cp`.** `cp` returns quietly when the destination refuses the write, so a caller can report success for work that never happened. Writes stage a temp file, move the old one aside, swap, and verify the byte count (`utilities/internal.nu`).
- **Absolute System32 paths.** `ps-exe` and `win-exe` resolve `powershell.exe`, `netstat.exe` and `taskkill.exe` from `%SystemRoot%\System32`. `CreateProcess` searches the current directory first, so a planted `powershell.exe` in a repo would otherwise run. Both raise when the tool is absent rather than falling back to a PATH name.
- **ASCII-escaped JSON across the PowerShell boundary.** PowerShell 5.1 writes CP437 and Nushell decodes CP1252, so non-ASCII would be mangled. Backends emit pure-ASCII JSON (`\u00e9`, with lone surrogates replaced by `\ufffd`); non-ASCII paths and menu labels travel through environment variables rather than argv, and returned titles are escaped in the same JSON.
- **`open-text` for encodings.** Readers use `open-text`, which decodes UTF-16 when the BOM says so, strips a UTF-8 BOM, and returns `null` for non-text. `aux-file-normalize` refuses NUL-bearing files and preserves a UTF-8 BOM (PowerShell 5.1 needs it on `.ps1`).
- **Bounded reads.** `aux-grep`, `aux-grep-count`, `aux-file-excerpt`, `aux-text-lines` and `aux-log-parse`/`aux-log-errors` take `--max-kb` (default 2048; `0` disables) and stream rather than materialising the file. `aux-asset-lint` has its own `--max-kb` (default 4096).
- **Desktop input is gated.** The four commands that can drive any application — `aux-window-post`, `aux-menu-click`, `aux-mouse-click`, `aux-dialog-accept` — accept `--dry-run` (resolve and return the plan, touch nothing) and require `--yes` or `AUX_ALLOW_DESKTOP_INPUT=1` for a real send. `aux-window-post` also allowlists `WM_NULL`/`WM_COMMAND`/`WM_KEYDOWN`/`WM_KEYUP`; other ids need `--any-msg`, and destructive ids need `--force`.
- **Child processes are argv lists, and a non-zero exit is a result.** `aux-run` and `aux-ps` take a program plus arguments (no shell string, so no quoting layer) and return `{exit, ok, stdout, stderr, duration_ms, timed_out}` instead of raising on a failing child; only an unusable invocation (empty argv, missing `--cwd`, program not found, non-`.ps1` script) raises. Timeouts return `exit: -1` with `timed_out: true` rather than hanging.

## What the suite enforces — and what it cannot

`tests/invariants_test.nu` runs on every suite invocation and checks:

- every module that exports a command is registered in `utilities/mod.nu`;
- every such module has a matching `tests/<module>_test.nu` (hyphens become underscores);
- every export is `aux-`-prefixed;
- `aux-catalog-check` reports no findings;
- every catalogued command's name appears (uncommented) in the test sources.

`aux-catalog-check` is the real catalogue contract: a documented↔loaded bijection, no empty INDEX rows, no command exported by two modules, and a full signature comparison of kind, name, type, optionality and default against `scope commands`.

What the suite cannot see:

- Whether a test *asserts* behaviour or merely mentions the command — the name check is a token match, not proof of coverage.
- Doc-comment quality. Doc comments are required by convention; presence of an `# Example` block is not enforced (0 commands currently lack one).
- Behaviour of external tools, or Windows-only commands on a non-Windows host. `aux-deps-check` reports availability; it does not exercise the commands.
- Race conditions, performance and encoder fidelity. The audit backlog in `docs/audit-2026-12.md` tracks the remaining gaps (`aux-grep-context --stdin` and the `aux-webview-children` rename); neither is a command that exists yet. (`aux-run` was on that list and has since shipped, in `utilities/run.nu`.)

Desktop tests are opt-in via `AUX_UI_TESTS=1`; the default run never focuses, clicks or messages a real window.

`scripts/check.ps1` is the pre-push gate and runs what the suite does not: `examples/run-all.nu`, `aux-catalog-check` (`catalogue`), `aux-nu-check` over `utilities/*.nu` and `tests/*.nu` (`syntax`), `aux-name-check` over docs, examples and snippets (`names`), `aux-doc-samples` over the docs (`samples`), `make-fixtures.ps1 -Verify` (`fixtures`), and an empty `git status --porcelain` (`working tree`). It stops at the first hard failure and reports the rest as SKIP.

## Why there is no compiled component

Nushell 0.117 has no `ffi`, `dlopen` or `register`, so no `.nu` file can load a native library. An earlier BetterC D shared library (`auxcore.dll`, `build.nu`, P/Invoke tests) was removed because nothing could call it. The PowerShell backends are the only out-of-process code, and they are plain scripts under `scripts/`, invoked through absolute paths.

## Where to add code

| Change | Where |
| --- | --- |
| A new file/search/text capability | the relevant `utilities/*.nu`, then `INDEX.md` and a test |
| Anything that spawns a process or times a closure | `utilities/run.nu` (`aux-run`, `aux-time`) |
| A PowerShell script runner | `utilities/ps.nu` (`aux-ps`, via `ps-exe`) |
| A static check over source or doc text | `utilities/nucheck.nu` (`aux-nu-check`, wraps `nu --ide-check`) / `utilities/namecheck.nu` (`aux-name-check`) / `utilities/doccheck.nu` (`aux-doc-samples`) |
| A new Win32 action | `utilities/win32.nu` plus `scripts/win32.ps1` |
| A process or port action | `utilities/process.nu` / `utilities/port.nu` (via `win-exe`) |
| A shared helper used by two modules | `utilities/internal.nu` (do not export it from `utilities/mod.nu`) |
| Catalogue parsing or search vocabulary | `utilities/catalog.nu` |
| A catalogue invariant | `utilities/catalog-check.nu` and `tests/catalog_check_test.nu` |
| A new external tool | the module that calls it, `utilities/deps.nu` (`used_by`, capability) and `DEPENDENCIES.md` |
| Documentation only | `docs/`, `README.md`, `SKILL.md`, `AGENTS.md`, `INDEX.md` |
