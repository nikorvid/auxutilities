# Dependencies

> **Stale.** No command currently shells out to Coreutils. The real externals are
> `git`, `powershell`/`pwsh`, `netstat`, `taskkill` and `magick` (ImageMagick); the Windows ones resolve to
> `%SystemRoot%\System32` and raise when
> missing. `aux-deps-check` still checks Coreutils and reports `ready: false`
> incorrectly — see `docs/audit-2026-12.md`, backlog item 1. The section below is
> kept until that rewrite lands.

## Coreutils for Windows

Source: https://github.com/microsoft/coreutils

A Microsoft-maintained build of [uutils/coreutils](https://github.com/uutils/coreutils), [findutils](https://github.com/uutils/findutils), and [grep](https://github.com/uutils/grep), packaged as a single multi-call binary for Windows. It supplies GNU-style commands and pipelines natively so scripts carry over from Linux, macOS, WSL, and containers. The project is currently in preview.

Install:

```powershell
winget install Microsoft.Coreutils
```

Or download a build from the [releases page](https://github.com/microsoft/coreutils/releases/latest). Manage installed utilities with `coreutils-manager --help` (for example, `coreutils-manager disable <utility name>`). PowerShell 7.4+ is required by the installer; 7.6+ is recommended for `~` support.

Check availability from this library:

```nu
use 'C:\workspace2\auxutilities\mod.nu' *
aux-deps-check
```

### Calling these tools from Nushell

Nushell has built-ins with the same names (`ls`, `cat`, `find`, `sort`, `date`, `echo`, ...). To guarantee the external Coreutils version runs, prefix the command with `^`:

```nu
^ls -la
^grep -n "pattern" file.txt
```

Do not rely on bare command names in utilities that need GNU behavior — the built-in will win. Similarly, avoid PowerShell aliases for these tools when binary-stream compatibility matters (`xargs`, `find`, ...).

### Windows caveats to account for

- **CRLF line endings** — byte-oriented behavior can observe a stray `\r` (for example `uniq` on the last line of a file without a trailing newline).
- **No `/dev/null`** — use `NUL`.
- **No POSIX signals** — only `Ctrl+C` works; `kill` and `timeout` are not shipped.
- **Path separators** — both `/` and `\` are accepted, but some utilities emit `\`-separated paths, which affects downstream piping.
- **Permissions / symlinks** — Windows uses ACLs rather than POSIX bits, so `find -perm` may differ; creating symlinks requires Developer Mode or elevation.
- **Intentionally dropped** — POSIX-only commands such as `chmod`, `chown`, `id`, `uname`, `dd`, `tty`, `who` are not shipped.

Refer to the upstream README for the full conflict table and notes.
