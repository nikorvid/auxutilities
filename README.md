# auxutilities

Small, reusable Nushell utilities shared by agents doing software-development work.

A pack of 48 `aux-`-prefixed Nushell commands for the work agents repeat: file search with line numbers, exact lines for edit anchors, process and port lookup, Win32 window control, git helpers, log and build-output parsing, plus checkers that keep docs, examples and the catalogue honest. `INDEX.md` is the full list.

## Getting started

Requires **Nushell ≥ 0.106** and **Windows** — the Win32, process and port commands are Windows-only; text, git, log and the checkers are portable. Then, from the repo root:

```nu
use mod.nu *
aux-catalog | length        # 48
```

If your clone lives elsewhere, the path is absolute and works from any directory:

```nu
# skip-check: your clone is at a different path
cd C:\path\to\auxutilities
use mod.nu *
```

**Why `*`?** `use mod.nu *` imports every public command under its own name. Without the `*` they are namespaced (`mod aux-grep`), which is more typing for no benefit here.

**Why `aux-`?** A glob import lands in the global namespace, so each command is prefixed to avoid shadowing a Nushell builtin such as `grep`, `open` or `cd`.

**Every command returns data, not prose.** `aux-grep` gives `{file, line, text}` records, `aux-port-check` a record, the checkers a list of findings. Filter and select the result instead of parsing text — that is the whole point of the library.

### Load it in every session

Add the absolute path to `config.nu` (`$nu.config-path` prints its location):

```nu
# skip-check: your clone is at a different path
use C:/path/to/auxutilities/mod.nu *
```

A script should use the absolute path as well. Inside this repo, `examples/*.nu` derive it from `path self`, so they run from any directory.

### Where to go next

| You want | Read |
| --- | --- |
| the full command list | [`INDEX.md`](INDEX.md) |
| "I know the task, not the command" | [`snippets/README.md`](snippets/README.md) |
| something that runs | [`examples/`](examples/README.md) — `examples/run-all.nu` runs them all |
| to add a command | [`templates/WALKTHROUGH.md`](templates/WALKTHROUGH.md) |
| why it is built this way | [`docs/architecture.md`](docs/architecture.md) |
| the conventions and gotchas | [`AGENTS.md`](AGENTS.md) |
| a specific error message | [`snippets/troubleshooting.md`](snippets/troubleshooting.md) |

## Layout

| Path | Purpose |
| --- | --- |
| `mod.nu` | Root module. `use ... *` this to load the whole library. |
| `utilities/` | One `.nu` module per utility group. |
| `utilities/mod.nu` | Aggregator — export each utility module here. |
| `utilities/internal.nu` | Private shared helpers (exe resolution, encoding, safe copy, glob escaping). Not exported. |
| `utilities/_template.nu` | Copy this when adding a new utility. |
| `AGENTS.md` | Agent notes: machine conventions and worked examples per command family. |
| `INDEX.md` | Agent-facing command catalog. Skills should point here. |
| `scripts/` | PowerShell backends (`win32`, `process`) plus repo tooling: `make-fixtures.ps1` and `check.ps1` (the pre-push gate: tests, examples, catalogue, syntax, names, samples, fixtures, clean tree); see `scripts/README.md`. |
| `DEPENDENCIES.md` | External tool dependencies, install steps, and Windows caveats. |
| `VERSION` | The library version the gate was last run against. |
| `.github/workflows/check.yml` | Runs `scripts/check.ps1 -Tier headless` on `windows-latest`. |
| `SKILL.md` | Skill definition that makes this repo directly consumable by an agent. |
| [docs/](docs/README.md) | Docs index — architecture, the 2026-12 audit with its backlog, and the agent-session diagram. |
| `examples/` | Runnable, self-contained usage examples, one script per command family; `examples/run-all.nu` runs them all; see `examples/README.md`. |
| `snippets/` | Task-first recipes for "I know the task, not the command"; see `snippets/README.md`. |
| `templates/` | Starter files for a new module, test, INDEX row and AGENTS.md section; `templates/WALKTHROUGH.md` is the end-to-end walkthrough; see `templates/README.md`. |
| `tests/` | `tests/run-tests.nu` (the whole suite), one `*_test.nu` per utility module, `fixtures/`, and `invariants_test.nu`. |

## Dependency

Requires Nushell ≥ 0.106 (tested on 0.117.1). The commands shell out to `git`, `powershell`/`pwsh`, `netstat`, `taskkill` and `magick` (ImageMagick); everything else is Nushell built-ins. Windows binaries are resolved by absolute path from `%SystemRoot%\System32` so a same-named executable in the current directory cannot be executed instead, and a missing tool raises from the command that needs it. `aux-deps-check` reports every tool as a `{name, found, path, capabilities, used_by, core}` row: `ready` is true when each required tool resolves and this Nushell meets the floor, `missing` lists absent required tools, and an absent tool is a row, never an error. `--only <capability>` (git, process, port, win32, screenshot, native) narrows the report to one command family and makes its tools required. `DEPENDENCIES.md` has the per-command contract.

There is no compiled component: the library is plain Nushell plus two PowerShell scripts. An earlier BetterC D shared library was removed — Nushell has no FFI, so nothing could call it.

## Verification

Three layers, each catching what the one below cannot:

1. **The suite** — `nu tests\run-tests.nu`, 20 files, per-file timeout, and a guard against a file that passes by running nothing.
2. **The gate** — `scripts/check.ps1` runs the suite, `examples/run-all.nu`, `aux-catalog-check` (INDEX ↔ code), `aux-nu-check` (syntax), `aux-name-check` (no doc naming a command that no longer exists), `aux-doc-samples` (every runnable doc sample actually runs), a fixture verify and a clean-tree check. `-Json` for machines, `-Tier headless` for a runner with no desktop.
3. **CI** — `.github/workflows/check.yml` runs the gate on `windows-latest` with `-Tier headless`, so the green means "green from a clean checkout", not "green on this machine".

The version is in `VERSION`; the gate is the thing to trust, and `pre-push check passed` is the only signal worth quoting.

## Add a utility

`templates/WALKTHROUGH.md` walks through this list end to end with a worked
example.

1. Copy `utilities/_template.nu` to `utilities/<name>.nu` and rename the command.
2. Add `export use <name>.nu *` to `utilities/mod.nu`.
3. Add `tests/<name>_test.nu` using `assert-equal` / `assert-true` / `assert-raises` from `tests/_assert.nu` — there is no built-in `assert`. A hyphen in the module name becomes an underscore here (`dev-env.nu` → `dev_env_test.nu`).
4. Add a row to `INDEX.md` so agents can discover it; `tests/invariants_test.nu` fails if the row and the command disagree.
5. Run the test harness.

## Packaging / skills

`INDEX.md` is the stable reference an agent skill should point to. `SKILL.md` is the skill body, installable as a skill in its own right; update it when the catalog changes. The repo is plain files, so it can be zipped, published, or git-installed without changing the layout.

## License

MIT — see [LICENSE](LICENSE).
