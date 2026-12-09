# snippets — copy-paste recipes for agent tasks

The command catalog (`INDEX.md`) answers "what exists". These files answer
"which command do I reach for when I know the task", with several short,
runnable snippets per task family.

Each `.nu` file:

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
Every `aux-` name used in these files is checked against the catalogue — see
[Command guard](#command-guard).

## Index

| Task | File | Commands used |
| --- | --- | --- |
| Where is a symbol defined / called? Which files mention it? | [`find-things.nu`](find-things.nu) | `aux-grep`, `aux-grep-count`, `aux-find-command` |
| Get the exact line for an edit anchor; check line endings first | [`edit-safely.nu`](edit-safely.nu) | `aux-file-excerpt`, `aux-file-normalize`, `aux-file-backup`, `aux-grep` |
| Is it running, what pid, is its port up, wait, stop it | [`app-lifecycle.nu`](app-lifecycle.nu) | `aux-process-find`, `aux-port-check`, `aux-wait-for-port`, `aux-process-stop-name`, `aux-process-stop-tree`, `aux-webview-children` |
| Parse a dub build, keep the errors, find the first failure | [`logs.nu`](logs.nu) | `aux-log-parse`, `aux-log-errors` |
| Screenshot a window, diff a baseline, accept a new one | [`visual.nu`](visual.nu) | `aux-window-list`, `aux-window-screenshot`, `aux-shot-diff`, `aux-shot-accept`, `aux-deps-check` |
| See a window without driving it: list, capture, plan a message | [`windows-observe.nu`](windows-observe.nu) | `aux-window-list`, `aux-window-focus`, `aux-window-screenshot`, `aux-window-post`, `aux-dialog-list`, `aux-menu-click` |
| What changed, staged vs unstaged, recent commits | [`repo-state.nu`](repo-state.nu) | `aux-git-root`, `aux-git-branch`, `aux-git-changed`, `aux-git-log` |
| Lint an asset folder, size budget, PNG dimensions | [`assets.nu`](assets.nu) | `aux-asset-lint` |
| What is missing here, which capability can work | [`diagnostics.nu`](diagnostics.nu) | `aux-deps-check`, `aux-tool-check`, `aux-semver-compare`, `aux-rust-path`, `aux-with-rust-env`, `aux-with-path`, `aux-find-command` |
| Read INDEX.md as data, search it by intent, verify it | [`catalogue.nu`](catalogue.nu) | `aux-catalog`, `aux-catalog-check`, `aux-find-command` |
| Can this machine do X today? One row per capability | [`readiness.nu`](readiness.nu) | `aux-deps-check`, `aux-semver-compare` |
| Run a build/test and keep its exit + stderr; time a step; drive a `.ps1` | [`running-things.nu`](running-things.nu) | `aux-run`, `aux-time`, `aux-ps` |
| Parse-check `.nu`, name-check docs, verify INDEX before a commit | [`verifying-things.nu`](verifying-things.nu) | `aux-nu-check`, `aux-name-check`, `aux-catalog-check` |
| Holding an error? Match the message, get the one-line fix | [`troubleshooting.md`](troubleshooting.md) | every module (error text) |
| Writing an `execute` call: correct parameter, paths, parallelism | [`code-mode.md`](code-mode.md) | `execute`, `search`, `tools.nushell.evaluate` |

## Troubleshooting by message

[`troubleshooting.md`](troubleshooting.md) is the error-first Markdown recipe:
it is keyed on the exact error strings the library raises, not on a task.
Start there when you already have a failure — `backup already exists:` goes to
`edit-safely.nu`, `no such window:` to `windows-observe.nu`, and so on. Each
entry quotes the fragment verbatim from `utilities/` so it is greppable.

[`code-mode.md`](code-mode.md) covers the boundary before any command runs: the
argument shape `execute` expects, why a path or a `$` disappears, and how to
batch calls. Reach for it when a tool call itself failed validation.

## Cross-reference

Go from a recipe to the full fixture-based script (`examples/`), then to the
authoritative row in [`../INDEX.md`](../INDEX.md). An example may cover more
than one snippet; the primary one is listed first.

| Snippet | Example | INDEX rows |
| --- | --- | --- |
| `find-things.nu` | `01-search.nu` | `aux-grep`, `aux-grep-count`, `aux-find-command` |
| `edit-safely.nu` | `08-workflow.nu`, `07-text.nu`, `01-search.nu` | `aux-file-excerpt`, `aux-file-normalize`, `aux-file-backup`, `aux-grep` |
| `app-lifecycle.nu` | `03-process-port.nu` | `aux-process-find`, `aux-process-children`, `aux-process-tree`, `aux-webview-children`, `aux-process-stop-name`, `aux-process-stop-tree`, `aux-port-check`, `aux-wait-for-port` |
| `logs.nu` | `04-log.nu` | `aux-log-parse`, `aux-log-errors` |
| `visual.nu` | `06-assets.nu`, `05-windows.nu` | `aux-window-list`, `aux-window-screenshot`, `aux-shot-diff`, `aux-shot-accept`, `aux-deps-check` |
| `windows-observe.nu` | `05-windows.nu` | `aux-window-list`, `aux-window-focus`, `aux-window-screenshot`, `aux-window-post`, `aux-dialog-list`, `aux-menu-click` |
| `repo-state.nu` | `02-git.nu`, `08-workflow.nu` | `aux-git-root`, `aux-git-branch`, `aux-git-changed`, `aux-git-log` |
| `assets.nu` | `06-assets.nu` | `aux-asset-lint` |
| `diagnostics.nu` | `02-git.nu` | `aux-deps-check`, `aux-tool-check`, `aux-semver-compare`, `aux-rust-path`, `aux-with-rust-env`, `aux-with-path` |
| `catalogue.nu` | `01-search.nu` | `aux-catalog`, `aux-catalog-check`, `aux-find-command` |
| `readiness.nu` | `02-git.nu` | `aux-deps-check`, `aux-semver-compare` |
| `running-things.nu` | — no example yet (`nu examples/coverage.nu` lists it) | `aux-run`, `aux-time`, `aux-ps` |
| `verifying-things.nu` | — no example yet (`nu examples/coverage.nu` lists it) | `aux-nu-check`, `aux-name-check`, `aux-catalog-check` |

The example coverage check is `nu examples/coverage.nu`; it proves every
catalogued command appears in at least one example. The guard below is the
snippets-side counterpart: it proves every command a recipe *mentions* exists.

## Command guard

Every `aux-` name used in `snippets/` must resolve to a row in
`INDEX.md`/`aux-catalog`; a miss is a typo or a stale name. The whole check is
one call, from the repository root:

```nu
use ./mod.nu *
aux-name-check (glob 'snippets/*.nu')
# {checked: 39, files: 13, unknown: []}
```

`unknown` lists `{file, line, name}` records in file and line order. `--fail`
raises with all of them instead of returning, which is what a hook wants:

```nu
aux-name-check (glob 'snippets/*.nu') --fail
```

The scan rule is `aux-name-check`'s, so it is predictable: comment lines are
skipped, a `.nu` file is read line by line, and a `.md` file only inside fenced
`nu` blocks. To catch a stale name in prose after a rename, pass the docs too:

```nu
let prose = ((glob 'docs/**/*.md') | append ['README.md' 'AGENTS.md'])
aux-name-check ((glob 'snippets/*.nu') | append $prose) --fail
```

Names match as whole tokens, so `aux-grep` is not satisfied by
`aux-grep-count`, and each file reports a name once at its first line. The
hand-rolled check in section 5 of [`catalogue.nu`](catalogue.nu) still runs for
the `aux-process-*` family-prefix form; the command above is authoritative.
