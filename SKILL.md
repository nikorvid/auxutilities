---
name: auxutilities
description: Reusable Nushell utilities for software-development tasks. Use instead of writing a one-off shell script — covers file search with line numbers, exact file excerpts for edits, process and port lookup, Win32 window control, git helpers, log and build-output parsing, and screenshot diffing.
---

# auxutilities

Shared Nushell utilities for agent-driven software development: 48 `aux-`-prefixed commands.

## Start here

Read `docs/architecture.md` for the module map and design rules, `AGENTS.md` for machine conventions and worked examples, then `INDEX.md` for the current catalog. Do not assume a command exists — `aux-find-command <word>` searches by intent, exact name, description, signature and module.

## Repository map

| Path | What it is |
| --- | --- |
| `INDEX.md` | Command catalog — the stable reference. |
| `AGENTS.md` | Per-command contract and Nushell gotchas. |
| `docs/architecture.md` | Module map, load path, safety conventions. |
| `snippets/` | Task → command recipes ([`snippets/README.md`](snippets/README.md)). |
| `examples/` | Runnable scripts per family; [`run-all.nu`](examples/run-all.nu) runs them all. |
| `templates/` | Starters for a module/test/INDEX row; [`WALKTHROUGH.md`](templates/WALKTHROUGH.md) is the end-to-end guide. |
| `scripts/` | PowerShell backends; [`check.ps1`](scripts/check.ps1) is the pre-push gate (tests, examples, catalogue, syntax, names, samples, fixtures, clean tree). |
| `tests/` | [`run-tests.nu`](tests/run-tests.nu) is the whole suite. |

## Load

From anywhere on this machine, use the absolute path:

```nu
# skip-check: absolute path for this machine
use 'C:\workspace2\auxutilities\mod.nu' *
```

From the repo root a relative path is enough — and this block is executed by the doc-sample gate, so it cannot rot:

```nu
use mod.nu *
aux-catalog | length    # 48
```

All commands are prefixed `aux-` so a glob import cannot shadow a Nushell builtin.

## Calling a utility

Most agent shells default to **PowerShell**, where quoting a Nushell one-liner is fragile. Prefer the nushell server (Code Mode only):

```js
// inside the `execute` tool
await tools.nushell.evaluate({
  input: "use 'C:/workspace2/auxutilities/mod.nu' *\naux-grep 'TODO' . --ext [d]"
})
```

Fallback: write a script file and run `nu <path>`; use forward slashes in glob-style paths.

## Before writing a one-off

| You are about to write | Use instead |
| --- | --- |
| `Select-String -Path <file> -Pattern <re>` | `aux-grep <re> <file>` → `{file, line, text}` |
| `(Select-String ... \| Measure-Object).Count` | `aux-grep-count <re> <path>` |
| reading lines to copy into an edit | `aux-file-excerpt <path> --pattern <re> --context 3` — untrimmed and indentation-exact (re-add the `\r` on a CRLF file) |
| `Get-Content` / manual line splitting | `aux-text-lines <path>` |
| fixing CRLF / lone CR | `aux-file-normalize <path> lf` (atomic, `--dry-run`) |
| a temp `.bak` before rewriting a file | `aux-file-backup <path>` (verified, `--force` to replace) |
| `{"exit=$LASTEXITCODE"}` / redirecting to temp files | `aux-run ['prog' 'arg']` → `{exit, ok, stdout, stderr, duration_ms}`; non-zero is a result, not a raise (`--envs`, not `--env`) |
| `[Diagnostics.Stopwatch]::StartNew()` around a block | `aux-time { ... }` → `{ms, result}` |
| `powershell -NoProfile -ExecutionPolicy Bypass -File x.ps1` | `aux-ps x.ps1` (System32-resolved; `--` before a dash-prefixed script arg) |
| `nu --ide-check <n>` / hand-parsing its JSON diagnostics | `aux-nu-check [files]` → `{file, severity, message, start, end}`; `--fail` for CI (the integer is `max_errors`, not an offset) |
| a hand-rolled "do these `aux-` names still exist" grep | `aux-name-check [files] --fail` → `{checked, files, unknown}` |
| trusting a doc's `nu` sample because it looks right | `aux-doc-samples [README.md docs/*.md] --fail` → `{files, checked, skipped, results}`; each block runs in a fresh nu |
| `Get-CimInstance Win32_Process -Filter ...` | `aux-process-find <name> --cmdline <re>` |
| `Stop-Process -Name` | `aux-process-stop-name <name> --tree` (`--dry-run` to inspect) |
| walking the process tree | `aux-process-tree <pid>` / `aux-process-children <pid>` |
| counting WebView2 children | `aux-webview-children <pid>` |
| `Get-NetTCPConnection -LocalPort N` | `aux-port-check N` / `aux-wait-for-port N` |
| `Add-Type` + `FindWindow`/`EnumWindows` | `aux-window-list [pid] [--all]` |
| `Add-Type` + `mouse_event`/`PostMessage` | `aux-mouse-click` / `aux-menu-click` / `aux-window-post` |
| driving a modal dialog | `aux-dialog-list <pid>` / `aux-dialog-accept <pid> --index N` |
| capturing a native window | `aux-window-screenshot <hwnd> <path>` |
| ImageMagick compare / promote a golden image | `aux-shot-diff` / `aux-shot-accept` |
| ad-hoc art/audio checks | `aux-asset-lint <dir>` |
| `$env:Path = 'x;' + $env:Path` | `aux-with-path x { ... }` / `aux-with-rust-env { ... }` |
| `dub build 2>&1 \| Select-String Error` | `aux-log-errors --dialect d` (`aux-log-parse` for all levels) |
| `git status --porcelain` parsing | `aux-git-changed` (also `aux-git-root`, `-branch`, `-log`) |
| checking a tool or version is available | `aux-deps-check` / `aux-tool-check` / `aux-semver-compare` |
| locating the project root | `aux-project-root [marker]` |
| finding or validating a utility | `aux-find-command <word>` / `aux-catalog-check` |

**If an edit fails with "Could not find oldString", stop retyping the line.** Use `aux-file-excerpt` — it returns the raw line with indentation intact.

## Reading large files

`aux-grep`, `aux-grep-count`, `aux-file-excerpt`, `aux-text-lines` and `aux-log-parse`/`aux-log-errors` stream and take `--max-kb` (default 2048; `0` disables the cap). `aux-grep`/`aux-grep-count` skip a file over the cap; `aux-file-excerpt`, `aux-text-lines` and the log parsers raise, naming the file and the flag. `aux-asset-lint` has its own `--max-kb` (default 4096).

## Desktop control is gated

The four commands that can drive any application — `aux-window-post`, `aux-menu-click`, `aux-mouse-click`, `aux-dialog-accept` — accept `--dry-run`, which resolves the target and returns the plan with `sent: false` without touching anything. A real send needs `--yes` or `AUX_ALLOW_DESKTOP_INPUT=1`. `aux-window-post` allowlists `WM_NULL`/`WM_COMMAND`/`WM_KEYDOWN`/`WM_KEYUP`; other messages need `--any-msg`, and destructive ids also need `--force`.

## Finding and validating commands

`aux-catalog` parses `INDEX.md` into records. `aux-find-command <word>` resolves intent first (`kill`, `server`, `callers`, `image`, `where-used`, `secret`, `dialog`, `log`), then exact names, then whole-word keywords. `aux-catalog-check` compares the catalog with the loaded commands — bijection, complete rows, no duplicate exports, full signatures — and raises on drift. `aux-name-check` is the other half: it scans `.nu` files and the ```nu fences of `.md` files for `aux-` names that the catalogue does not contain, which is how a doc or example gets caught referencing a renamed command.

## Before a push

Four checks, in this order — syntax, stale names, catalogue drift, doc samples:

```nu
# skip-check: run by hand, not as a doc sample
use 'C:\workspace2\auxutilities\mod.nu' *

aux-nu-check (glob utilities/*.nu) --fail              # syntax: no Error diagnostics
aux-name-check ((glob snippets/*.nu) ++ (glob examples/*.nu) ++ (glob docs/*.md) ++ ['SKILL.md' 'AGENTS.md' 'README.md']) --fail
aux-catalog-check                                      # INDEX <-> loaded commands, no drift
aux-doc-samples ((glob docs/*.md) ++ ['SKILL.md' 'README.md' 'AGENTS.md']) --fail

print 'pre-push checks passed'
```

`scripts/check.ps1` runs all four as its `syntax`, `names`, `catalogue` and `samples` sections, plus the test suite, `examples/run-all.nu`, `make-fixtures.ps1 -Verify` and a clean-working-tree check.

**The `aux-` prefix is reserved for real commands.** `aux-name-check` matches `\baux-[a-z0-9-]+\b` in `.nu` files and in the fenced `nu` blocks of `.md` files, so a temp directory or demo variable named `aux-…` is reported as an unknown command. Use `demo-search` / `tmp-output`, not `aux-example-search` / `aux-tmp-output`.

## Native core

Everything here is Nushell plus two PowerShell backends — there is no DLL, no `build.nu` and no FFI boundary. An earlier BetterC D core was removed: Nushell has no `ffi`/`dlopen`, so no `.nu` file could call it and nothing did.

## Dependencies

No command calls Coreutils; `DEPENDENCIES.md` and `aux-deps-check` say so, and the check mirrors the real call sites. The external tools are `git`, `powershell`/`pwsh`, `netstat`, `taskkill` and `magick`. Windows tools are resolved by absolute path from `%SystemRoot%\System32`, so a `powershell.exe` in the current directory is never executed, and a missing tool raises from the command that needs it. `aux-deps-check --only <capability>` narrows the report.

## Conventions

- One module per utility group in `utilities/`; every public command is `aux-` prefixed, has a `#` doc comment, returns records, and is referenced by a test. `tests/invariants_test.nu` enforces the prefix, INDEX row, module registration and test reference; `aux-catalog-check` enforces the catalogue contract.
- When adding a utility, follow `utilities/_template.nu`, register it in `utilities/mod.nu`, add a test, and add a row to `INDEX.md`. 0 commands still lack an `# Example` block.
- Run `nu C:\workspace2\auxutilities\tests\run-tests.nu` after changes, and `scripts/check.ps1` before a push (it adds the catalogue, syntax, names and samples gates). Desktop tests are opt-in via `AUX_UI_TESTS=1`.
