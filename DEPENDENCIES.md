# Dependencies

auxutilities is plain Nushell plus two PowerShell backends. There is no compiled component, no FFI boundary, and no Coreutils dependency. `aux-deps-check` reports which of the tools below resolve on the current host.

## Nushell version

Requires **Nushell 0.106 or newer** (0.117.1 is what is tested here). Two reasons:

- `log.nu` relies on `parse --regex` returning `null` for an unmatched optional group; before 0.106 it returned an empty string, which then fails an `into int`.
- `catalog.nu`, `process.nu` and `win32.nu` use `path self` at parse time (available since 0.101), so on an older release the whole `use mod.nu *` fails at import.

`aux-deps-check` reports `nushell: {version, minimum, meets_min}`. Versions are compared numerically component by component, so `0.99` is correctly older than `0.106`. `ready` is false when `meets_min` is false, whatever the tools say.

## Tools

| Tool | Used by | Core | If absent |
| --- | --- | --- | --- |
| `git` | `aux-git-root`, `aux-git-branch`, `aux-git-changed`, `aux-git-log` | yes | those four raise; everything else works |
| `powershell` / `pwsh` | `aux-process-find --cmdline`, `aux-window-screenshot`, `aux-menu-click`, `aux-window-list`, `aux-window-focus`, `aux-window-post`, `aux-mouse-click`, `aux-dialog-list`, `aux-dialog-accept` | on Windows | those raise; `aux-process-find` without `--cmdline` still works through the native `ps` table |
| `netstat.exe` | `aux-port-check`, `aux-wait-for-port` | on Windows | both raise instead of reporting the port free |
| `taskkill.exe` | `aux-process-stop-name`, `aux-process-stop-tree` (not `--dry-run`) | on Windows | the kill raises; the plan-only paths still work |
| `magick` (ImageMagick) | `aux-shot-diff` | no | `aux-shot-diff` raises with an install hint; `aux-shot-accept` does not need it |

"Core" means required for the library to promise its behaviour on that OS. ImageMagick is optional: only one command needs it, and it fails with a hint when it is missing.

## How a tool is resolved

- `git` and `magick` come from `PATH` (Nushell's `which`, ignoring built-ins).
- PowerShell is `%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe` when present, otherwise `pwsh` from `PATH`. The absolute path is tried first so a `powershell.exe` planted in the working directory cannot be executed instead.
- `netstat.exe` and `taskkill.exe` are resolved from `%SystemRoot%\System32`, not from `PATH`.

Resolution lives in `utilities/internal.nu` (`ps-exe`, `win-exe`); a command that needs a missing tool raises with the path it tried.

## `aux-deps-check`

Returns one record:

```nu
{
  ready: bool          # no core tool missing AND nushell.meets_min is true
  tools: [{name, found, path, used_by, core}]  # one row per tool, always
  missing: [string]    # absent core tools
  install_hints: {}    # hints for the absent tools that have one
  nushell: {version, minimum, meets_min}
}
```

An absent tool is a row with `found: false` and a null `path`, never an error. `core` is set from the current OS, so on macOS or Linux the Windows-only tools are non-core and their absence does not make `ready` false. Only `git` is core there; the port, process-stop and Win32 commands are unavailable. Below the Nushell floor, `ready` is false even if every tool resolves.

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
