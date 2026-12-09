# Agent notes for auxutilities

Shared utilities for development tasks on this Windows machine. Load the library first:

```nu
# skip-check: absolute path for this machine
use 'C:\workspace2\auxutilities\mod.nu' *
```

All public commands are `aux-` prefixed so a glob import cannot shadow Nushell builtins. `INDEX.md` is the command catalog — check it before assuming a utility exists. When you know the task but not the command, start with `snippets/README.md` (task → command recipes) or `examples/` (runnable scripts); `docs/README.md` maps the documentation.

Other entry points: `examples/run-all.nu` runs every example; `templates/WALKTHROUGH.md` walks through adding a command end to end; `scripts/check.ps1` is the pre-push gate (tests, examples, catalogue, syntax, names, samples, fixtures, clean tree); `tests/run-tests.nu` is the suite on its own (see Verification below).

## Discovering the environment

- `aux-project-root [marker] [path]` walks up from `path` (default `$env.PWD`) to a marker (`.git`, `Cargo.toml`, `INDEX.md`, ...) and returns null when it never finds one; use it instead of hardcoding `C:\workspace2\...` in scripts.
- `aux-tool-check --tools [git cargo dmd]` reports found / external / path for tools, one row each. A missing tool is a row with `found: false` and an empty path, never an error — that is the whole point of the command. `which` returns a table with `command`, `path`, and `type`; built-ins have an empty `path`, so filter on `path` when you need a real executable.
- `aux-catalog` parses `INDEX.md` into records; `aux-find-command <word>` resolves intent first (`kill`, `server`, `callers`, `image`, `where-used`), then command names, descriptions, signatures and modules. `aux-catalog-check` verifies the catalogue against the live commands — it raises on drift. Use these instead of guessing a command name.
- `aux-deps-check [--only [git process port win32 screenshot native]]` reports each external tool as `{name, found, path, capabilities, used_by, core}` plus the Nushell version floor; filtering narrows `ready` to the capabilities you asked about.
- `$env.PATH` is a `list<string>` in this Nushell, not a `;`-delimited string. `$env.PWD` is the current directory.

## Git and text helpers

- `aux-git-root`, `aux-git-branch`, `aux-git-changed`, and `aux-git-log` all take an optional repository `path` (default `$env.PWD`). `aux-git-changed` returns `{status, staged, file, old}` records and takes `--staged`; the paths are raw UTF-8 parsed from `-z`, so renames, spaces and non-ASCII names survive. `aux-git-log --count n` returns `{hash, subject}` records.
- `aux-file-normalize <path> lf|crlf` fixes line endings in place (CRLF, lone CR and LF) and returns `{path, ending, changed}` — no write when the file is already right. It refuses UTF-16 and preserves a UTF-8 BOM, because a BOM is load-bearing for `.ps1` on PowerShell 5.1.
- `aux-text-squeeze` collapses whitespace runs, `aux-text-lines` returns trimmed non-empty lines, and `aux-file-backup` writes `<path>.bak`, refuses to clobber an existing backup without `--force`, and returns `{source, backup, bytes}`.

## Searching files

- `aux-grep <pattern> [path] [--ext [d nu]] [--ignore-case]` returns `{file, line, text}` records with 1-based line numbers. `path` may be a file or a directory (default `$env.PWD`); directories are walked recursively and `.git`, `node_modules`, `target`, `obj`, `bin`, `.venv` and `__pycache__` are pruned unless you pass `--all`. Binary files are skipped; `--max-kb 0` removes the size cap (2048 KB by default). `--ext` is case-insensitive.
- `aux-grep-count` runs the same scan and returns just the number of matching lines.
- `aux-file-excerpt <path> --line N | --pattern <regex> [--context 2]` returns `{line, text}` with leading whitespace intact, which is what makes it usable as an edit anchor — retyping a trimmed line is the usual cause of "Could not find oldString". Lines are split on LF/CRLF/lone CR and the `\r` of a CRLF pair is dropped, so re-add `\r` when editing a CRLF file.
- Line numbers from `aux-grep`, `aux-file-excerpt` and the `read` tool all agree (1-based), so they chain directly.

## Running things

- `aux-run [cmd: list<string>] [--cwd P] [--timeout N] [--stdin S] [--envs {}]` runs a program and returns `{command, cwd, exit, ok, stdout, stderr, duration_ms, timed_out}`. `cmd` is an argv list, never a shell string, so there is no quoting layer and an argument containing a space stays one argument. A non-zero exit is a **result** (`ok: false`), not a raise; only an empty argv, a missing `--cwd`, a program that cannot be found, or a negative `--timeout` raises. `exit` is `-1` on timeout. `--cwd` and `--envs` apply to the child only and do not leak into the caller's shell state. `--stdin` is piped to the child; without it the child sees closed stdin. `--envs` is a record merged over the inherited environment — it is **`--envs`, plural: `--env` is rejected with "`env` used as variable name / already a builtin variable"**, because `$env` is a Nushell builtin. `--timeout` is seconds and `0` waits forever. `duration_ms` comes from `date now`, so it is wall-clock, not monotonic: a clock step can make it short, long or negative, so never use it as a deadline or a benchmark.
- `aux-time { ... }` returns `{ms, result}` for a closure; a closure that raises propagates its error and no partial timing is returned. Use it instead of `[Diagnostics.Stopwatch]::StartNew()`. Same wall-clock caveat as `aux-run`.
- `aux-ps <script.ps1> [...args] [--timeout N]` runs a PowerShell script file and returns `{script, exit, ok, stdout, stderr, duration_ms, timed_out}`. It resolves the interpreter through `internal.nu`'s `ps-exe` (System32, or a real `pwsh`), never a bare `powershell` that PATH or the current directory could shadow, and runs `powershell -NoProfile -ExecutionPolicy Bypass -File <abs> <args...>`. A non-zero exit is a result; only an unknown path, a non-file, a non-`.ps1` path or a negative timeout raises. Put Nushell's `--` before a dash-prefixed script argument (`aux-ps x.ps1 -- -Verify`) or Nushell reads it as an `aux-ps` flag.

## Checking things

- `aux-nu-check [files: list<string>] [--limit N] [--fail]` returns one `{file, severity, message, start, end}` record per diagnostic, `[]` when every file is clean. It replaces the three steps this cost an agent every time: finding the flag, hitting `Invalid value for --ide-check / Provide a whole number`, and hand-parsing the raw JSON lines. `--limit` is passed straight to `--ide-check`, whose integer is **`max_errors`** — a cap on diagnostics per file (nu's source stops at `idx >= max_errors`), not a byte offset, so `--limit 1` reports the first error only. nu exits 0 even when diagnostics exist, so the command returns data by default; a non-zero nu exit means it could not read the file and raises naming it. `--fail` raises a one-line summary when any diagnostic is `Error`. `start`/`end` are byte offsets; `hint` lines and duplicate diagnostics are dropped.
- `aux-name-check [files: list<string>] [--fail]` returns `{checked, files, unknown: [{file, line, name}]}` — every `aux-` name used by those files that the catalogue does not contain. Scan rule: comment lines are skipped everywhere; a `.md` file is scanned only inside fenced `nu` blocks; every other file is scanned line by line. Names match as whole tokens (`\baux-[a-z0-9-]+\b`), so `aux-grep` is not satisfied by `aux-grep-count`, and each file reports a name once at its first line. `--fail` raises listing every `name at file:line`. Run it after a rename, over `README.md`, `AGENTS.md`, `SKILL.md`, `docs/*.md`, `examples/*.nu` and `snippets/*.nu` — it is the check that catches a doc still naming a command that no longer exists.
- `aux-doc-samples [files: list<string>] [--fail]` returns `{files, checked, skipped, results}`: each fenced `nu` block runs in a fresh `nu --no-config-file -c` from the repository root with a 60-second limit, and `results` holds one `{file, block, status, exit, detail}` per block (`status` is `pass`, `fail` or `skip`). A block is skipped when it carries `# skip-check`, a placeholder like `<path>`, a lone `...`, or a line ending in `…` — running a half-written example would report a failure that is really an incomplete sample. `--fail` raises after the scan, naming the first failing block. Run it after editing a doc: it is the difference between a sample that looks right and one that runs.

### The pre-push sequence

Four checks, in this order — syntax, stale names, catalogue drift, doc samples:

```nu
# skip-check: run by hand, not as a doc sample (it would re-run every sample below)
use 'C:\workspace2\auxutilities\mod.nu' *

aux-nu-check (glob utilities/*.nu) --fail              # syntax: no Error diagnostics
aux-name-check ((glob snippets/*.nu) ++ (glob examples/*.nu) ++ (glob docs/*.md) ++ ['SKILL.md' 'AGENTS.md' 'README.md']) --fail   # no unknown aux- names
aux-catalog-check                                      # INDEX <-> loaded commands, no drift
aux-doc-samples ((glob docs/*.md) ++ ['SKILL.md' 'README.md' 'AGENTS.md']) --fail   # every doc sample still runs

print 'pre-push checks passed'
```

`scripts/check.ps1` runs all four as its `syntax`, `names`, `catalogue` and `samples` sections, plus `tests/run-tests.nu`, `examples/run-all.nu`, `make-fixtures.ps1 -Verify` and a clean-working-tree check. One command before a push, and no step is optional.

## Naming

- **The `aux-` prefix is reserved for real commands.** `aux-name-check` treats every `\baux-[a-z0-9-]+\b` token in `.nu` files and in the fenced `nu` blocks of `.md` files as a command reference, so anything it cannot find in `INDEX.md` is reported as unknown. Temp directories, fixture files and demo variables are not commands: name them `demo-search`, `tmp-output.nu`, `scratch-path`, never `aux-example-search`, `aux-tmp-output.nu` or `aux-demo`. One session produced eight false positives from `aux-example-*` temp folders — the checker was right that no such command exists, and the names had to change. Use `demo-` or `tmp-` for anything that is not a catalogued `aux-` command.

## Game development

- `aux-log-parse` / `aux-log-errors` turn log text into `{level, message, line, log_line, file, column}` records. Pipe text in or pass a path. Levels come back lowercase so `error` also matches `script error`; `at:` continuation lines are folded into the record above them. `line` is the source line when the format carries one (DMD does), otherwise the line in the log; `log_line` is always the position in the log. A UTF-8 BOM is stripped.
- `--dialect d` parses DMD output instead: `source\app.d(12,5): Error: msg` yields a populated `file` and `column`, and DUB's own bare `Error: ...` lines still come through with nulls. `--dialect auto` runs both grammars and keeps whichever matched more lines, which is what you want for `dub build o+e>| aux-log-errors --dialect d`. Engine records always carry `file` and `column` as null, so the shape never varies.
- `aux-shot-diff <baseline> <candidate> [--fuzz 1%]` counts differing pixels with `magick compare -metric AE`. `magick` is not installed here, so it reports an install hint rather than failing obscurely. A `magick compare` exit code of 1 means "images differ" — that is a result, not an error; any other failure raises instead of reporting `changed: false`.
- `aux-shot-accept <baseline> <candidate> [--mkdir] [--dry-run]` promotes the candidate to the baseline and returns absolute `{baseline, candidate, bytes}`. It refuses an empty file, a `.png` that is not a PNG, a candidate that is the baseline itself, and a missing destination directory without `--mkdir` (one level only), so a broken capture cannot destroy the golden image. `--dry-run` returns the plan without writing. Treat accepting a new golden image as a deliberate, reviewed step.
- `aux-asset-lint [dir] [--max-kb 4096]` flags naming violations, disallowed extensions, oversize files, and non-power-of-two PNG dimensions. Point it at an art/audio folder rather than a project root — source and documentation extensions are skipped and node_modules/.git pruned; an unreadable directory raises rather than reporting clean.
- Headless engines cannot screenshot (dummy renderer), and baselines only compare across the same renderer/GPU. Take golden images with a real renderer or the diffs will flake.

## Nushell rules that keep scripts working

- The `assert` command is not available here. Use the helpers in `tests/_assert.nu`: `assert-equal`, `assert-true`, `assert-raises` (with `--match` so the test asserts *why*, not just that something failed), and `assert-parse-fails` (try/catch cannot see a parse error — an unknown flag aborts the file before any assertion runs).
- `path` has `relative-to`, not `rel-to`. `is-empty` is available; `contains` is not (`str contains` for strings, `in` for lists).
- No command shells out to Coreutils — the real externals are `git`, `powershell`/`pwsh`, `netstat`, `taskkill` and `magick`, all resolved through `utilities/internal.nu`. `DEPENDENCIES.md` and `aux-deps-check` mirror those call sites.
- Text interpolation only expands inside `$"..."` with parens: `$"x=(1 + 2)"`. `$"{name}"` is NOT interpolation — it stays literal and silently produces a broken glob. Single-quoted strings stay literal, including Windows backslashes; `'\'` is a one-character backslash.
- `ls` does not expand a plain string into a glob: write `ls ($pattern | into glob)`. It errors when nothing matches, so wrap it in `do -i { ... } | default []`.
- `ls` reports `size` as `filesize`, which will not compare against an `int` — convert with `| into int`.
- **`cp` returns quietly when the destination refuses the write** — a read-only or locked target leaves the old file untouched and the pipeline continues, so a command that trusts `cp` reports success for work it never did. Use `internal.nu`'s `copy-verified` (stage → move aside → swap → check byte count) in anything that writes, or verify the result yourself.
- **Never round-trip a UTF-8 file through PowerShell `Get-Content` / `Set-Content` on 5.1** — it decodes UTF-8 as ANSI and writes a BOM, so every em-dash becomes `â€”` and `INDEX.md` looked corrupted right after a catalogue row was removed. Use the `edit` tool, or Nushell (`open --raw` then `save`), which preserve the bytes.
- Run one-liners as `nu -c '...'` with SINGLE outer quotes so PowerShell does not expand `$`.
- A `bool = false` parameter is **positional**, not a flag: `[path: string, all: bool = false]` is called as `cmd path true`, not `cmd path --all`. Declare a real switch as `--all` with no type annotation — `--all: bool` is a parse error ("Type annotations are not allowed for boolean switches").
- Do not assert `describe | str starts-with 'list'`: a non-empty list of records describes as `table<...>` and an empty one as `list<any>`. Match `^(list|table)` or check `columns` instead.
- A rest parameter `[...args: string]` rejects `-Flag` style calls ("doesn't have flag -A"). Take `[args: list<any>]` positionally and spread it into the external command with `...$args`.
- An interpolated string cannot begin with `(`: `$"(?i)($name)"` is parsed as a subexpression call and fails with "Command `?i` not found". Concatenate instead — `('(?i)' + $name)`.
- `$in` is bound to the *previous expression in the block*, not to the command's piped input. Reading it after any other statement yields null, so capture it first: `let piped = ($in | default "")`. Adding a validation `if` above `let source = ($in | ...)` silently empties the input.

## Building Rust on this machine

- Host toolchain is `x86_64-pc-windows-gnu`; its linker is not on PATH by default. Prepend MSYS2's UCRT bin before cargo commands: `aux-with-rust-env { ^cargo build }`.
- `aux-with-path <dir-or-list> { ... }` is the general form — use it for anything else that needs a directory prepended (`dmd`, `dub`, a vendored toolchain). It rejects a path that does not exist or is a file, rather than silently building a broken `PATH`.
- `aux-rust-path` returns `C:\msys64\ucrt64\bin`, or errors if it is absent. There is no MSVC toolchain here — do not suggest MSVC builds.
- `cargo install --path . --locked` reinstalls a local binary; do not add `--release` (release is already the default).

## Native windows, menus, and dialogs

- `aux-window-screenshot <hwnd> <path>` captures DWM extended frame bounds (attribute 9), so the DWM shadow is excluded. A plain `GetWindowRect` + `CopyFromScreen` pulls in neighbouring windows.
- `aux-menu-click <hwnd> "File>Open"` clicks a Win32 menu via `GetMenu` → `GetSubMenu` → `GetMenuItemID` + `PostMessage(WM_COMMAND)`. Works for Electrobun/Electron menus even when the item's `role` is unsupported. Two Win32 traps: `GetMenuString` must be called with `MF_BYPOSITION` (`0x400`) — with flags `0` it means `MF_BYCOMMAND`, every label reads empty, and the walk silently finds nothing — and real labels carry a `\t`-prefixed accelerator (`&Open\tCtrl+O`) that has to be stripped before comparing. That bug made the command wholly non-functional until it was caught.
- `aux-dialog-list <pid>` lists **visible** `#32770` child dialogs; `aux-dialog-accept <pid>` dismisses the first one with `WM_COMMAND` id 1 and raises `no dialog found` when there is none. Modals block `CloseMainWindow`, so use the message instead.
- `aux-window-list [pid] [--all]` returns `{hwnd, pid, title, class, visible}` records — this is how you obtain an `hwnd` for every other window command. Without a pid it lists visible top-level windows only (roughly 20); `--all` returns every one (roughly 320).
- `aux-window-focus <hwnd>` restores and foregrounds a window, returning `OK`, or `RAISED` when Windows' foreground lock refused it and the window was only lifted in the z-order; it raises when it could do neither. `aux-window-post <hwnd> <msg> [w] [l]` sends a raw message (`WM_COMMAND` 0x111, `WM_KEYDOWN` 0x100 with a virtual-key in `w`) — it can close a window or press a button in any app, so resolve the hwnd first. `aux-mouse-click <x> <y> [left|right|middle]` moves the real cursor in logical (96-dpi) coordinates, which may be negative for a monitor left of or above the primary.
- The four desktop-driving commands — `aux-window-post`, `aux-menu-click`, `aux-mouse-click`, `aux-dialog-accept` — all return `{action, target, planned, sent}` and all take `--dry-run`, which resolves the target, validates it, and returns `sent: false` without touching anything. `target` carries `{hwnd, pid, title, class}` for window operations and `{pid, hwnd, title}` for dialogs.
- A real send additionally needs `--yes` or `AUX_ALLOW_DESKTOP_INPUT=1`, otherwise the command refuses and prints the resolved target in the error so the caller can decide: `aux-window-post: refusing to post 0x0 to 'Program Manager' (pid 2520); re-run with --yes, or --dry-run to inspect`. Only the exact string `1` counts as enabled. Target validation happens before the gate, so a bad hwnd still says `no such window`.
- `aux-window-post` allowlists `WM_NULL`, `WM_COMMAND`, `WM_KEYDOWN`/`WM_KEYUP`; any other id needs `--any-msg`, and state-destroying ids (`WM_CLOSE`, `WM_QUERYENDSESSION`, `WM_SYSCOMMAND`, `SC_CLOSE`) need `--any-msg --force`. `aux-dialog-accept` refuses when several visible dialogs exist unless `--index` picks one, and refuses a dialog with no button id 1 rather than reporting success.
- All of them raise on failure rather than printing stderr, and report one line: `invalid hwnd: 0`, `no such window: 1`, `window is minimised: N`, `unknown button: ...`. The JSON they return is ASCII-escaped, so a non-ASCII window title survives; paths and menu labels travel through the environment because argv mangles them.
- `aux-webview-children <pid>` counts `msedgewebview2.exe` descendants — a quick signal that a WebView2 window actually loaded.
- These wrap `scripts/win32.ps1`. If a window needs `PrintWindow(hwnd, hdc, 2)` (PW_RENDERFULLCONTENT) to render WebView2 content, note that it keeps the shadow margin — the screenshot helper above uses DWM bounds instead.

## Process cleanup

- `aux-process-children <pid>` / `aux-process-tree <pid>` inspect the process tree (`ps` exposes `pid` and `ppid`).
- `aux-process-find <name>` searches by name using the native `ps` table (fast, no child process), returning `{pid, ppid, name, cmdline, started}`. Both patterns are case-insensitive regexes matched anywhere, so `venus` also matches `venus.exe`. Add `--cmdline <regex>` to search arguments or full paths — that is how you tell two copies of the same exe apart; it reads `Win32_Process` because `ps` has no command line, and `cmdline`/`started` are null otherwise.
- `aux-process-stop-name <name> [--tree] [--dry-run]` stops every match and returns `{matched, stopped, blocked}`. It refuses an empty or match-everything pattern, never targets this process or its ancestors, and skips OS-critical names (`csrss`, `lsass`, `winlogon`, `svchost`, `explorer`, ...) — those land in `blocked` instead of being killed.
- `aux-process-stop-tree <pid> [--dry-run]` stops a pid and its descendants via `taskkill /PID <pid> /T /F`, refusing pid 0-4, this process and its ancestors, and protected names. Returns `{pid, name, tree, stopped}` and surfaces taskkill's stderr when it fails.
- `--dry-run` on either command resolves the target and returns the plan without killing anything — use it when the match set is not obvious.
- `taskkill` needs the space form — `/PID 1234`, never `/PID=1234`, which it rejects as an invalid argument. This bit `aux-process-stop-tree` until it was fixed.

## Ports

- `aux-port-check <port>` returns `{port, listening, protocol, address, pid, process}`, resolving the owning process name. A free port is `listening: false` with nulls. Backed by one `netstat.exe -ano` call (~20ms), not a PowerShell cmdlet. `false` means netstat ran and saw no listener on that port; if netstat fails, is missing, or exits 0 with no parseable rows, the command **raises** rather than answering — so re-running `netstat` "to be sure" is wasted work.
- "Listening" is decided from the **foreign** address (`0.0.0.0:0` or `[::]:0` for TCP), not from the state word, so a localised `netstat` parses correctly; UDP has no state and counts as listening. **Do not reimplement this by grepping for `LISTENING`** — that silently reports every port free on a non-English Windows. The positional parse and the empty-table guard are `internal.nu`'s `parse-socket-table`, tested directly because a fake binary is not needed to reach them.
- `aux-wait-for-port <port> [--timeout 30] [--interval 250]` polls until the port opens and returns the same record; it raises on timeout. Use it after `Start-Process` instead of a fixed `sleep`. The deadline uses `date now`, so a system clock step can shorten or extend the wait.

## No compiled component

Everything here is Nushell plus two PowerShell backends — there is no DLL to build and no FFI boundary. (An earlier BetterC D core was removed: Nushell has no `ffi`/`dlopen`, so no `.nu` file could call it and nothing did.)

## Verification

```nu
nu tests\run-tests.nu
```

Run this after any change. `tests/invariants_test.nu` enforces the things prose cannot: INDEX and the loaded commands agree, every row is complete, no command is exported by two modules, every module is registered in `utilities/mod.nu`, every command is referenced by a test, and INDEX parameter names match `scope commands`.

Shared helpers live in `utilities/internal.nu` (not exported from `mod.nu`): `ps-exe`/`win-exe` resolve System32 binaries so a planted `powershell.exe` in the current directory cannot be executed, `open-text` handles BOM and UTF-16, `copy-verified` is the only safe way to write a file, and `glob-root`/`escape-glob` keep a directory named `[x]` or `Program Files (x86)` searchable.

Desktop tests are opt-in — `AUX_UI_TESTS=1` — because the suite must never click, focus or message a real window.
