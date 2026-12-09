# auxutilities — command index

Agent-facing catalog. This is the source of truth for what is available and how to load it. Skills should point to this file rather than duplicating the list.

## Load

```nu
use 'C:\workspace2\auxutilities\mod.nu' *
```

All commands use the `aux-` prefix so a glob import does not shadow Nushell builtins.

## Native core

Everything here is plain Nushell plus two PowerShell backends (`scripts/win32.ps1`, `scripts/process.ps1`). There is no compiled component and no FFI boundary. (An earlier BetterC D shared library was removed: Nushell has no `ffi`/`dlopen`, so no `.nu` file could call it and no command did.)

## Dependencies

No command calls Coreutils. The external tools are `git`, `powershell`/`pwsh`, `netstat`, `taskkill` and `magick`; the Windows ones are resolved by absolute path from `%SystemRoot%\System32`. Run `aux-deps-check` to see whether a tool is available. [DEPENDENCIES.md](DEPENDENCIES.md) has the per-command contract. See [docs/architecture.md](docs/architecture.md) for the module map and design conventions.

## Commands

| Command | Module | Signature | Description |
| --- | --- | --- | --- |
| `aux-hello` | `utilities/example.nu` | `[name: string = "world"]` | Smoke-test example: greet a name. Replace with a real utility. |
| `aux-deps-check` | `utilities/deps.nu` | `[--only: list<string> = []]` | Every external tool as `{name, found, path, capabilities, used_by, core}`; filter by capability (`git`, `process`, `port`, `win32`, `screenshot`, `native`); missing/install hints for the selection; an absent tool is a row, never an error. |
| `aux-semver-compare` | `utilities/deps.nu` | `[a: string, b: string]` | Compare dotted numeric versions numerically; returns -1, 0 or 1. |
| `aux-project-root` | `utilities/project.nu` | `[marker: string = ".git", path?: string]` | Walk up from `path` to the nearest directory containing `marker`; null when absent. |
| `aux-tool-check` | `utilities/project.nu` | `[--tools: list<string> = ["nu" "git" "cargo" "dmd" "gcc" "powershell" "winget"]]` | Report found/external/path for development tools; a missing tool is a row, not an error. |
| `aux-rust-path` | `utilities/dev-env.nu` | `[]` | Return the MSYS2 UCRT bin path. |
| `aux-with-rust-env` | `utilities/dev-env.nu` | `[closure: closure]` | Run a closure with UCRT bin prepended to PATH. |
| `aux-with-path` | `utilities/dev-env.nu` | `[dirs: any, closure: closure]` | Run a closure with one directory, or a list, prepended to PATH. |
| `aux-run` | `utilities/run.nu` | `[cmd: list<string>, --cwd: string, --timeout: int = 0, --stdin: string, --envs: record = {}]` | Run an argv list, capturing `{command, cwd, exit, ok, stdout, stderr, duration_ms, timed_out}`; a non-zero exit is a result, `--timeout` kills and reports `timed_out`. |
| `aux-time` | `utilities/run.nu` | `[closure: closure]` | Time a closure in whole milliseconds; returns `{ms, result}`. |
| `aux-ps` | `utilities/ps.nu` | `[script: string, ...args: any, --timeout: int = 0]` | Run a PowerShell script through the resolved `powershell.exe`, capturing `{script, exit, ok, stdout, stderr, duration_ms, timed_out}`. |
| `aux-process-children` | `utilities/process.nu` | `[pid: int]` | List direct children of a pid. |
| `aux-process-tree` | `utilities/process.nu` | `[pid: int]` | List all descendants of a pid. |
| `aux-webview-children` | `utilities/process.nu` | `[pid: int]` | Count WebView2 child processes. |
| `aux-process-stop-tree` | `utilities/process.nu` | `[pid: int, --dry-run]` | Stop a pid and its descendants; refuses self, ancestors and OS-critical names. |
| `aux-process-find` | `utilities/process.nu` | `[name?: string, --cmdline: string]` | Find processes by name and/or command line as `{pid, ppid, name, cmdline, started}`. |
| `aux-process-stop-name` | `utilities/process.nu` | `[name: string, --tree, --dry-run]` | Stop processes matching a name; returns `{matched, stopped, blocked}`; refuses a pattern that matches every process. |
| `aux-port-check` | `utilities/port.nu` | `[port: int]` | Who listens on a port: `{port, listening, protocol, address, pid, process}`. |
| `aux-wait-for-port` | `utilities/port.nu` | `[port: int, --timeout: int = 30, --interval: int = 250]` | Block until a port listens; raises on timeout. |
| `aux-window-screenshot` | `utilities/win32.nu` | `[hwnd: int, path: string]` | Capture a window via DWM bounds; refuses a minimised window; writes beside the target and renames into place. |
| `aux-menu-click` | `utilities/win32.nu` | `[hwnd: int, item: string, --dry-run, --yes]` | Click a Win32 menu item by exact path (strips mnemonics, TAB accelerators, trailing ellipsis); returns `{action, target, planned, sent}`. |
| `aux-dialog-list` | `utilities/win32.nu` | `[process_id: int]` | List visible `#32770` dialogs owned by a pid. |
| `aux-dialog-accept` | `utilities/win32.nu` | `[process_id: int, --index: int, --dry-run, --yes]` | Accept a visible modal dialog; refuses when several are open unless `--index` picks one; returns `{action, target, planned, sent}`. |
| `aux-window-list` | `utilities/win32.nu` | `[process_id?: int, --all]` | List top-level windows as `{hwnd, pid, title, class, visible}`; visible only unless `--all`. |
| `aux-window-focus` | `utilities/win32.nu` | `[hwnd: int]` | Raise a window and try to foreground it; returns `OK` or `RAISED`, raises if it can do neither. |
| `aux-window-post` | `utilities/win32.nu` | `[hwnd: int, msg: int, w: int = 0, l: int = 0, --any-msg, --force, --dry-run, --yes]` | Post a raw Windows message; allowlists `WM_NULL`/`WM_COMMAND`/`WM_KEYDOWN`/`WM_KEYUP`; others need `--any-msg`, destructive ids also `--force`; returns `{action, target, planned, sent}`. |
| `aux-mouse-click` | `utilities/win32.nu` | `[x: int, y: int, button: string = "left", --dry-run, --yes]` | Move the cursor and click in logical (96-dpi) coordinates; gated like the other desktop commands. |
| `aux-git-root` | `utilities/git.nu` | `[path?: string]` | Absolute root of a git repository (bare repos included). |
| `aux-git-branch` | `utilities/git.nu` | `[path?: string]` | Current branch name; empty on a detached HEAD. |
| `aux-git-changed` | `utilities/git.nu` | `[path?: string, --staged]` | Changed files as `{status, staged, file, old}`; NUL-parsed, so renames and non-ASCII paths survive. |
| `aux-git-log` | `utilities/git.nu` | `[path?: string, --count: int = 5]` | Recent commits as `{hash, subject}` records. |
| `aux-file-normalize` | `utilities/text.nu` | `[path: string, ending: string = "lf", --dry-run]` | Normalize CRLF/CR/LF atomically (stage, swap, verify); returns absolute `{path, ending, changed}`; refuses UTF-16, preserves a UTF-8 BOM. |
| `aux-text-squeeze` | `utilities/text.nu` | `[text: string]` | Collapse whitespace runs to one space. |
| `aux-text-lines` | `utilities/text.nu` | `[path: string, --max-kb: int = 2048]` | Non-empty, trimmed lines from a file; streams, strips a BOM, `--max-kb 0` removes the cap. |
| `aux-file-backup` | `utilities/text.nu` | `[path: string, --force, --dry-run]` | Copy a file to `<path>.bak` with the result verified; returns absolute `{source, backup, bytes}`; refuses to clobber without `--force`. |
| `aux-grep` | `utilities/search.nu` | `[pattern: string, path?: string, --ext: list<string> = [], --ignore-case, --max-kb: int = 2048, --all]` | Regex-search files; `{file, line, text}` records; `--ext` is case-insensitive, `--max-kb 0` disables the cap. |
| `aux-grep-count` | `utilities/search.nu` | `[pattern: string, path?: string, --ext: list<string> = [], --ignore-case, --max-kb: int = 2048, --all]` | Count matching lines without returning the records. |
| `aux-file-excerpt` | `utilities/search.nu` | `[path: string, --line: int, --pattern: string, --context: int = 2, --max-kb: int = 2048]` | Untrimmed lines around an anchor, as `{line, text}`; streams, splits LF/CRLF/lone-CR, strips a BOM; `--max-kb 0` removes the cap. |
| `aux-catalog` | `utilities/catalog.nu` | `[]` | Parse the command table into records. |
| `aux-find-command` | `utilities/catalog.nu` | `[pattern: string]` | Search commands, descriptions, signatures and modules. |
| `aux-catalog-check` | `utilities/catalog-check.nu` | `[--no-fail]` | Check INDEX.md against live commands: bijection, complete rows, duplicate exports and full signature (kind/type/optionality/default); raises unless `--no-fail`. |
| `aux-nu-check` | `utilities/nucheck.nu` | `[files: list<string>, --limit: int = 100, --fail]` | Syntax-check Nushell files via `nu --ide-check`; one `{file, severity, message, start, end}` record per diagnostic, `[]` when clean; `--fail` raises on any Error. |
| `aux-name-check` | `utilities/namecheck.nu` | `[files: list<string>, --fail]` | Check `aux-` names used by files against the catalogue; comments skipped, `.md` scans only fenced `nu` blocks; `--fail` raises with unknown locations. |
| `aux-doc-samples` | `utilities/doccheck.nu` | `[files: list<string>, --fail]` | Run every fenced `nu` block in Markdown; returns `{files, checked, skipped, results}` with one `{file, block, status, exit, detail}` per block; placeholders, bare `...`, `# skip-check` and lines ending in `…` are skipped; `--fail` raises naming the first failing block. |
| `aux-log-parse` | `utilities/log.nu` | `[path?: string, --dialect: string = "engine", --max-kb: int = 2048]` | Parse a log into `{level, message, line, log_line, file, column}`; streams, `line` is the source line when known; dialects `engine`, `d`, `auto`. |
| `aux-log-errors` | `utilities/log.nu` | `[path?: string, --dialect: string = "engine", --max-kb: int = 2048]` | Only the error-level records from a log. |
| `aux-shot-diff` | `utilities/shot.nu` | `[baseline: string, candidate: string, --fuzz: string = "0%"]` | Count differing pixels; needs `magick`, raises when the comparison itself fails. |
| `aux-shot-accept` | `utilities/shot.nu` | `[baseline: string, candidate: string, --mkdir, --dry-run]` | Promote the candidate to the baseline; returns absolute `{baseline, candidate, bytes}`; refuses empty, non-PNG or same-file candidates; `--mkdir` creates one level. |
| `aux-asset-lint` | `utilities/asset.nu` | `[dir?: string, --max-kb: int = 4096]` | Lint assets: naming, extension allowlist, size budget, power-of-two PNGs. |

## Authoring conventions

- One `.nu` file per utility group under `utilities/`.
- Public commands are `export def`, prefixed `aux-`, with a `#` doc comment; add an `# Example` block when the call is not obvious (0 commands still lack one).
- Register the module in `utilities/mod.nu` with `export use <name>.nu *`.
- Add `tests/<name>_test.nu` using the helpers in `tests/_assert.nu` (`assert-equal`, `assert-true`, `assert-raises`, `assert-parse-fails`); this Nushell has no built-in `assert`. Module names with a hyphen become an underscore in the test filename (`dev-env.nu` → `dev_env_test.nu`).
- Keep this index updated; `tests/invariants_test.nu` fails if a row, the command and its parameters disagree.

## Verification

```nu
nu C:\workspace2\auxutilities\tests\run-tests.nu
```
