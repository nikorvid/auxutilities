# snippets — copy-paste recipes for agent tasks

The command catalog (`INDEX.md`) answers "what exists". These files answer
"which command do I reach for when I know the task", with several short,
runnable snippets per task family.

Each file:

- starts with `#!/usr/bin/env nu` and `use ../mod.nu *`, so it runs from any
  directory;
- is split into `# ---` sections, one per step of the task;
- leaves `<placeholders>` in commented lines — edit the path/pid/pattern, then
  uncomment;
- keeps a few uncommented live examples that run safely against this repository.

Run any of them as-is:

```nu
nu snippets/find-things.nu
```

Copy a single snippet into a REPL after:

```nu
use C:\workspace2\auxutilities\mod.nu *
```

Nothing here sends desktop input or stops a process except as a `--dry-run`.

## Index

| Task | File | Commands used |
| --- | --- | --- |
| Where is a symbol defined / called? Which files mention it? | [`find-things.nu`](find-things.nu) | `aux-grep`, `aux-grep-count`, `aux-find-command` |
| Get the exact line for an edit anchor; check line endings first | [`edit-safely.nu`](edit-safely.nu) | `aux-file-excerpt`, `aux-file-normalize`, `aux-file-backup`, `aux-grep` |
| Is it running, what pid, is its port up, wait, stop it | [`app-lifecycle.nu`](app-lifecycle.nu) | `aux-process-find`, `aux-port-check`, `aux-wait-for-port`, `aux-process-stop-name`, `aux-process-stop-tree`, `aux-webview-children` |
| Parse a dub build, keep the errors, find the first failure | [`logs.nu`](logs.nu) | `aux-log-parse`, `aux-log-errors` |
| Screenshot a window, diff a baseline, accept a new one | [`visual.nu`](visual.nu) | `aux-window-list`, `aux-window-screenshot`, `aux-shot-diff`, `aux-shot-accept`, `aux-deps-check` |
| What changed, staged vs unstaged, recent commits | [`repo-state.nu`](repo-state.nu) | `aux-git-root`, `aux-git-branch`, `aux-git-changed`, `aux-git-log` |
| Lint an asset folder, size budget, PNG dimensions | [`assets.nu`](assets.nu) | `aux-asset-lint` |
| What is missing here, which capability can work | [`diagnostics.nu`](diagnostics.nu) | `aux-deps-check`, `aux-tool-check`, `aux-semver-compare`, `aux-rust-path`, `aux-with-rust-env`, `aux-with-path`, `aux-find-command` |
