# Dependencies

auxutilities is plain Nushell plus two PowerShell backends. There is no compiled component, no FFI boundary, and no Coreutils dependency. `aux-deps-check` reports which of the tools below resolve on the current host.

## Nushell version

Requires **Nushell 0.106 or newer** (0.117.1 is what is tested here). Two reasons:

- `log.nu` relies on `parse --regex` returning `null` for an unmatched optional group; before 0.106 it returned an empty string, which then fails an `into int`.
- `catalog.nu`, `process.nu` and `win32.nu` use `path self` at parse time (available since 0.101), so on an older release the whole `use mod.nu *` fails at import.

`aux-deps-check` reports `nushell: {version, minimum, meets_min}`. Versions are compared numerically component by component, so `0.99` is correctly older than `0.106`. `ready` is false when `meets_min` is false, whatever the tools say.

## Tools

Contract per tool: which commands need it, and what a caller sees when it is
missing. `raise` means only the listed commands stop; the rest of the library
keeps working. `degrade` means a fallback path still works.

| Tool | Capability | Commands that need it | When it is missing |
| --- | --- | --- | --- |
| `git` | `git` | `aux-git-root`, `aux-git-branch`, `aux-git-changed`, `aux-git-log` | `raise` - those four fail with Nushell's "External command failed" |
| `powershell` / `pwsh` | `process`, `win32` | `aux-window-screenshot`, `aux-menu-click`, `aux-window-list`, `aux-window-focus`, `aux-window-post`, `aux-mouse-click`, `aux-dialog-list`, `aux-dialog-accept`, `aux-ps`, and `aux-process-find --cmdline` | `raise`; `degrade` for `aux-process-find` without `--cmdline`, which uses the native `ps` table and never calls PowerShell |
| `netstat.exe` | `port` | `aux-port-check`, `aux-wait-for-port` | `raise` - never reports a port free when the tool itself failed |
| `taskkill.exe` | `process` | `aux-process-stop-name` (real stop only), `aux-process-stop-tree` (real stop only) | `raise` on a real stop; `degrade` for `--dry-run` and `aux-process-find`, `aux-process-children`, `aux-process-tree`, `aux-webview-children`, which are native |
| `magick` (ImageMagick) | `screenshot` | `aux-shot-diff` | `raise` with an install hint; `degrade` for `aux-shot-accept`, which never calls it |
| none | `native` | `aux-grep`, `aux-grep-count`, `aux-file-excerpt`, `aux-file-normalize`, `aux-text-*`, `aux-file-backup`, `aux-log-*`, `aux-catalog*`, `aux-find-command`, `aux-asset-lint`, `aux-project-root`, `aux-tool-check`, `aux-deps-check`, `aux-semver-compare`, `aux-shot-accept`, the `aux-with-*`/`aux-rust-path` helpers, the tooling lane below and `aux-hello` | row only - no external tool is involved |

### Needs no external tool

The tooling lane added later also needs no entry in the report: it spawns
`$nu.current-exe`, never a PATH lookup.

| Command | What it spawns |
| --- | --- |
| `aux-run` | an argv program; no shell, no PATH assumption beyond the program named |
| `aux-time` | nothing - it times a closure in-process |
| `aux-nu-check` | `$nu.current-exe --no-config-file --ide-check` |
| `aux-name-check` | nothing - it reads files and `INDEX.md` |
| `aux-doc-samples` | `$nu.current-exe --no-config-file -c` per fenced block, through `aux-run` |

They still need the Nushell floor above; a host without `nu` cannot run the
library at all.

"Core" means required for the library to promise its behaviour on that OS:
`git` everywhere; PowerShell, netstat and taskkill on Windows. ImageMagick is
optional in the default report - only one command needs it - but selecting the
`screenshot` capability makes it required.

## Capabilities

`aux-deps-check --only <list>` filters the report to the tools that serve the
selected capabilities:

| Capability | Tool(s) | Commands it covers |
| --- | --- | --- |
| `git` | `git` | the four `aux-git-*` helpers |
| `process` | PowerShell, `taskkill.exe` | process lookup (command line), PowerShell script run (`aux-ps`), stop, tree, webview count |
| `port` | `netstat.exe` | `aux-port-check`, `aux-wait-for-port` |
| `win32` | PowerShell | window list/focus/post, menu click, mouse click, dialogs, window screenshot |
| `screenshot` | `magick` | `aux-shot-diff`, `aux-shot-accept` |
| `native` | none | everything built from Nushell built-ins only |

Under `--only`, every tool backing a selected capability is required, so
`ready` answers "can the selected capabilities work here?" - `--only screenshot`
is false when `magick` is absent, even though the unfiltered `ready` ignores
that optional tool. `--only native` returns an empty tool list and is ready
whenever the Nushell floor is met. An unknown capability raises and lists the
valid names.

## How a tool is resolved

- `git` and `magick` come from `PATH` (Nushell's `which`, ignoring built-ins).
- PowerShell is `%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe` when present, otherwise `pwsh` from `PATH`. The absolute path is tried first so a `powershell.exe` planted in the working directory cannot be executed instead.
- `netstat.exe` and `taskkill.exe` are resolved from `%SystemRoot%\System32`, not from `PATH`.

Resolution lives in `utilities/internal.nu` (`ps-exe`, `win-exe`); a command that needs a missing tool raises with the path it tried.

## `aux-deps-check`

Returns one record:

```nu
{
  ready: bool          # no required tool missing AND nushell.meets_min is true
  tools: [{name, found, path, capabilities, used_by, core}]  # one row per tool
  missing: [string]    # absent required tools (core, or the --only selection)
  install_hints: {}    # hints for the absent tools that have one
  nushell: {version, minimum, meets_min}
}
```

An absent tool is a row with `found: false` and a null `path`, never an error. `core` is set from the current OS, so on macOS or Linux the Windows-only tools are non-core and their absence does not make the unfiltered `ready` false. Only `git` is core there; the port, process-stop and Win32 commands are unavailable. Below the Nushell floor, `ready` is false even if every tool resolves.

`--only <capability list>` restricts `tools`, `missing` and `install_hints` to the selected capabilities and makes their tools required (see the capability table above). An unknown capability raises with the valid names.

## Install

```powershell
winget install Git.Git
winget install ImageMagick.ImageMagick.Q16-HDRI
winget install Microsoft.PowerShell   # only needed where powershell.exe is absent
```

`netstat.exe`, `taskkill.exe` and Windows PowerShell ship with Windows; nothing needs installing for them. Use the platform's own package manager for the first three elsewhere.

Do not install Coreutils for Windows: no command calls it. Earlier revisions of this page described it; that dependency never existed in the code.

## Notes

- Nushell built-ins (`ls`, `cat`, `find`, `sort`, ...) are what the library uses. Prefix with `^` only for the tools above.
- CRLF: `aux-grep`, `aux-file-excerpt`, `aux-text-lines` and the log parsers split LF, CRLF and lone CR themselves. Byte-oriented external tools may still see a stray `\r`.
- Windows has no `/dev/null`; use `NUL` in shell pipelines. ImageMagick's `null:` is a program argument, not a path, so it is unaffected.
- There are no POSIX signals on Windows; only Ctrl+C works.
