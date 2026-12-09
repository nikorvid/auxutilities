# auxutilities examples

Runnable, self-contained examples for the `aux-` commands. Each script:

- creates its own fixtures under `$env:TEMP` and removes them before exiting;
- prints labelled results (tables, records or NUON) rather than a bare "ok";
- runs standalone from any working directory with `nu <path>/<script>.nu`,
  loading the library through a path derived from the script's own location.

```nu
nu examples/01-search.nu          # from the repo root
cd examples; nu run-all.nu        # every example + the coverage check, one exit code
nu examples/run-all.nu --list     # names only
nu examples/run-all.nu --filter log   # only 04-log.nu; exits non-zero if nothing matches
```

Process, port and window examples start their own fixture (a loopback listener
on an OS-chosen port, a self-closing WinForms window, a self-owned message box)
so results do not depend on this machine's live services or windows. Desktop
commands run with `--dry-run`, which resolves and validates the target but never
sends. `aux-window-focus` only raises the script's own fixture, and the modal
dialog fixture is dismissed by stopping the fixture process, not by posting
`WM_COMMAND`.

`git`, `powershell`/`netstat` (Windows) are needed by the relevant examples;
`magick` is optional and `aux-shot-diff` is skipped cleanly when it is absent.

## Index

| Script | Demonstrates | Commands |
| --- | --- | --- |
| `01-search.nu` | grep a fixture tree, pull edit anchors, discover commands | `aux-grep`, `aux-grep-count`, `aux-file-excerpt`, `aux-catalog`, `aux-find-command`, `aux-catalog-check`, `aux-project-root` |
| `02-git.nu` | inspect a throwaway repo and probe the toolchain | `aux-git-root`, `aux-git-branch`, `aux-git-changed`, `aux-git-log`, `aux-project-root`, `aux-tool-check`, `aux-semver-compare`, `aux-deps-check`, `aux-with-path`, `aux-rust-path`, `aux-with-rust-env` |
| `03-process-port.nu` | inspect a self-hosted process and its owned port | `aux-process-find`, `aux-process-children`, `aux-process-tree`, `aux-webview-children`, `aux-process-stop-name` (dry run), `aux-process-stop-tree` (dry run), `aux-port-check`, `aux-wait-for-port` |
| `04-log.nu` | parse engine and DMD logs, errors only | `aux-log-parse` (engine, d, auto, piped), `aux-log-errors` |
| `05-windows.nu` | list, capture, focus and plan input for fixture windows | `aux-window-list`, `aux-window-screenshot`, `aux-window-focus`, `aux-window-post` (dry run), `aux-menu-click` (dry run), `aux-mouse-click` (dry run), `aux-dialog-list`, `aux-dialog-accept` (dry run) |
| `06-assets.nu` | lint an asset tree, promote and diff a golden image | `aux-asset-lint`, `aux-shot-accept`, `aux-shot-diff` |
| `07-text.nu` | squeeze, list, back up and normalise line endings | `aux-text-squeeze`, `aux-text-lines`, `aux-file-backup`, `aux-file-normalize` |
| `08-workflow.nu` | a realistic read-only agent loop on this repo | `aux-grep`, `aux-file-excerpt`, `aux-text-squeeze`, `aux-file-backup`, `aux-file-normalize` (dry run), `aux-git-changed` |
| `09-tooling.nu` | run, time, and check PowerShell, Nushell and docs | `aux-run`, `aux-time`, `aux-ps`, `aux-nu-check`, `aux-name-check`, `aux-doc-samples` |

`coverage.nu` diffs the command names used by these scripts against
`aux-catalog` and exits non-zero if any documented command is missing.
`run-all.nu` runs every example and the coverage check as child processes,
printing `PASS`/`FAIL` and a total. `--filter <text>` narrows the run to examples
whose filename contains that text (coverage is skipped), `--list` prints the
selected names, and a run that selects nothing exits non-zero.

## Command coverage

```nu
nu coverage.nu
```

The check reads executable lines only (comment lines are skipped, so a name in
a header comment does not count) and ignores fixture directory names. Current
state: **48/48 commands covered, no exceptions.**

If a future command truly cannot be demonstrated without a live desktop or
ImageMagick, add it to `exceptions` in `coverage.nu` and explain why here.
Today there is no such command: `magick` is optional-by-skip, and the desktop
commands are demonstrated with `--dry-run` against self-owned fixtures.

The catalogue itself is `../INDEX.md`; run `aux-catalog-check` after changing
any command signature.
