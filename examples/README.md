# auxutilities examples

Runnable, self-contained examples for the `aux-` commands. Each script:

- creates its own fixtures under `$env:TEMP` and removes them before exiting;
- prints labelled results (tables, records or NUON) rather than a bare "ok";
- runs standalone from this directory with `nu <script>.nu`, loading the library
  through `use ../mod.nu *`.

```nu
cd examples
nu 01-search.nu
```

Process, port and window examples start their own fixture (a loopback listener
on an OS-chosen port and a self-closing WinForms window) so results do not
depend on this machine's live services or windows. Nothing is killed, focused or
clicked: stop and desktop commands are exercised with `--dry-run`, which resolves
and validates the target but never sends.

`git`, `powershell`/`netstat` (Windows) are needed by the relevant examples;
`magick` is optional and `aux-shot-diff` is skipped cleanly when it is absent.

## Index

| Script | Demonstrates | Commands |
| --- | --- | --- |
| `01-search.nu` | grep a fixture tree, pull edit anchors, discover commands | `aux-grep`, `aux-grep-count`, `aux-file-excerpt`, `aux-catalog`, `aux-find-command`, `aux-catalog-check` |
| `02-git.nu` | inspect a throwaway repo and probe the toolchain | `aux-git-root`, `aux-git-branch`, `aux-git-changed`, `aux-git-log`, `aux-project-root`, `aux-tool-check`, `aux-semver-compare`, `aux-deps-check`, `aux-with-path`, `aux-rust-path`, `aux-with-rust-env` |
| `03-process-port.nu` | inspect a self-hosted process and its owned port | `aux-process-find`, `aux-process-children`, `aux-process-tree`, `aux-webview-children`, `aux-process-stop-name` (dry run), `aux-process-stop-tree` (dry run), `aux-port-check`, `aux-wait-for-port` |
| `04-log.nu` | parse engine and DMD logs, errors only | `aux-log-parse` (engine, d, auto, piped), `aux-log-errors` |
| `05-windows.nu` | list, capture and plan messages for a fixture window | `aux-window-list`, `aux-window-screenshot`, `aux-window-post` (dry run), `aux-menu-click` (dry run), `aux-dialog-list` |
| `06-assets.nu` | lint an asset tree, promote and diff a golden image | `aux-asset-lint`, `aux-shot-accept`, `aux-shot-diff` |
| `07-text.nu` | squeeze, list, back up and normalise line endings | `aux-text-squeeze`, `aux-text-lines`, `aux-file-backup`, `aux-file-normalize` |

The catalogue itself is `../INDEX.md`; run `aux-catalog-check` after changing
any command signature.
