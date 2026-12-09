---
name: auxutilities
description: Reusable Nushell utilities for software-development tasks. Use instead of writing a one-off shell script — covers file search with line numbers, exact file excerpts for edits, process and port lookup, Win32 window control, git helpers, log and build-output parsing, and screenshot diffing.
---

# auxutilities

Shared Nushell utilities for agent-driven software development.

## Start here

Read `AGENTS.md` in this directory for machine conventions and worked examples, then `INDEX.md` for the current command catalog. Do not assume a command exists — check the index first (`aux-find-command <word>` searches it).

## Load

```nu
use 'C:\workspace2\auxutilities\mod.nu' *
```

All commands are prefixed `aux-` so a glob import cannot shadow a Nushell builtin.

## Calling a utility

Most agent shells default to **PowerShell**, which is why config-file helpers get hand-rolled as `Select-String`, `Get-CimInstance` and `Add-Type` blocks. State the call path deliberately:

**Preferred — the nushell server, no shell quoting at all.** It is reachable through Code Mode only; there is no top-level `nushell-evaluate` tool.

```js
// inside the `execute` tool
await tools.nushell.evaluate({
  input: "use 'C:/workspace2/auxutilities/mod.nu' *\naux-grep 'TODO' . --ext [d]"
})
```

Use forward slashes in the path: `aux-grep` normalises them, but a glob-style string must have `/`, never `\`.

**Fallback — the shell tool runs PowerShell, so write a script file.** Inline `nu -c '...'` breaks as soon as the script needs a single quote, because PowerShell eats or strips the quoting. Write the script with the write tool and run it:

```nu
#!/usr/bin/env nu
use 'C:\workspace2\auxutilities\mod.nu' *
aux-grep 'TODO' . --ext [d] | to nuon
```

```powershell
nu C:\Users\porky\AppData\Local\Temp\opencode\task.nu
```

## Before writing a one-off

| You are about to write | Use instead |
| --- | --- |
| `Select-String -Path <file> -Pattern <re>` | `aux-grep <re> <file>` → `{file, line, text}` |
| `(Select-String ... \| Measure-Object).Count` | `aux-grep-count <re> <path>` |
| reading lines to copy into an edit | `aux-file-excerpt <path> --pattern <re> --context 3` — untrimmed and indentation-exact (the `\r` of a CRLF pair is dropped, so re-add it when the file is CRLF) |
| `Get-CimInstance Win32_Process -Filter ...` | `aux-process-find <name> --cmdline <re>` |
| `Stop-Process -Name` | `aux-process-stop-name <name> --tree` |
| `Get-NetTCPConnection -LocalPort N` | `aux-port-check N` / `aux-wait-for-port N` |
| `Add-Type` + `FindWindow`/`EnumWindows` | `aux-window-list` |
| `Add-Type` + `mouse_event`/`PostMessage` | `aux-mouse-click` / `aux-window-post` |
| `$env:Path = 'x;' + $env:Path` | `aux-with-path x { ... }` |
| `dub build 2>&1 \| Select-String Error` | `aux-log-errors --dialect d` |
| `git status --porcelain` parsing | `aux-git-changed` |
| a temp `.bak` copy before rewriting a file | `aux-file-backup` |

**If an edit fails with "Could not find oldString", stop retyping the line.** Use `aux-file-excerpt` — it returns the raw line with indentation intact. Trimmed listings are the usual cause of the mismatch, and CRLF is the other one (`aux-file-normalize <path> lf`).

## Native core

Everything here is Nushell plus two PowerShell backends — there is no DLL, no `build.nu` and no FFI boundary. (An earlier BetterC D core was removed: Nushell has no `ffi`/`dlopen`, so no `.nu` file could call it and nothing did.)

## Dependencies

No command currently shells out to Coreutils, despite what `DEPENDENCIES.md` and `aux-deps-check` still say — that check is stale. The real external dependencies are `git`, `powershell`/`pwsh`, `netstat`, `taskkill` and `magick`; the Windows ones are resolved by absolute path from `%SystemRoot%\System32`, so a `powershell.exe` sitting in the current directory is never executed. A missing tool raises from the command that needs it, naming the tool.

## Conventions

- One module per utility group in `utilities/`.
- Every public command is `aux-` prefixed, has a `#` doc comment, and is referenced by a test in `tests/` (12 commands still lack an `# Example` block). `tests/invariants_test.nu` enforces the prefix, the INDEX row, module registration and the test reference.
- When adding a utility, follow `utilities/_template.nu`, register it in `utilities/mod.nu`, add a test, and add a row to `INDEX.md`.
- Run `nu C:\workspace2\auxutilities\tests\run-tests.nu` after changes.
