# auxutilities

Small, reusable Nushell utilities shared by agents doing software-development work.

A pack of 48 `aux-`-prefixed Nushell commands for the work agents repeat: file search with line numbers, exact file excerpts for edit anchors, process and port lookup, Win32 window control, git helpers, log and build-output parsing, screenshot diffing, running a child process (`aux-run`, `aux-ps`) and timing a closure (`aux-time`), syntax, stale-name and doc-sample checks (`aux-nu-check`, `aux-name-check`, `aux-doc-samples`), catalogue validation (`aux-catalog-check`) and dependency/version introspection (`aux-deps-check`, `aux-semver-compare`). Every command is tested — 20 test files — and the suite checks that the catalogue, the code and the tests agree.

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
| `SKILL.md` | Skill definition that makes this repo directly consumable by an agent. |
| [docs/](docs/README.md) | Docs index — architecture, the 2026-12 audit with its backlog, and the agent-session diagram. |
| `examples/` | Runnable, self-contained usage examples, one script per command family; `examples/run-all.nu` runs them all; see `examples/README.md`. |
| `snippets/` | Task-first recipes for "I know the task, not the command"; see `snippets/README.md`. |
| `templates/` | Starter files for a new module, test, INDEX row and AGENTS.md section; `templates/WALKTHROUGH.md` is the end-to-end walkthrough; see `templates/README.md`. |
| `tests/` | `tests/run-tests.nu` (the whole suite), one `*_test.nu` per utility module, `fixtures/`, and `invariants_test.nu`. |

## Dependency

Requires Nushell ≥ 0.106 (tested on 0.117.1). The commands shell out to `git`, `powershell`/`pwsh`, `netstat`, `taskkill` and `magick` (ImageMagick); everything else is Nushell built-ins. Windows binaries are resolved by absolute path from `%SystemRoot%\System32` so a same-named executable in the current directory cannot be executed instead, and a missing tool raises from the command that needs it. `aux-deps-check` reports every tool as a `{name, found, path, capabilities, used_by, core}` row: `ready` is true when each required tool resolves and this Nushell meets the floor, `missing` lists absent required tools, and an absent tool is a row, never an error. `--only <capability>` (git, process, port, win32, screenshot, native) narrows the report to one command family and makes its tools required. `DEPENDENCIES.md` has the per-command contract.

There is no compiled component: the library is plain Nushell plus two PowerShell scripts. An earlier BetterC D shared library was removed — Nushell has no FFI, so nothing could call it.

## Use it

From Nushell:

```nu
use 'C:\workspace2\auxutilities\mod.nu' *

aux-grep 'export def aux-grep' utilities --ext [nu] | select file line text
```

That returns `{file, line, text}` records — every command returns data, so you filter the result instead of parsing prose. For a smoke check that the module loads at all, `aux-catalog | length` returns the documented command count.

Or add the `use` line to your `config.nu` so the utilities load in every session.

Because commands are glob-imported into the global scope, every public command is prefixed `aux-` to avoid colliding with Nushell builtins or other libraries.

## Run the tests

```nu
nu C:\workspace2\auxutilities\tests\run-tests.nu
```

Before a push, `scripts/check.ps1` runs the whole gate: the suite, `examples/run-all.nu`, `aux-catalog-check`, `aux-nu-check`, `aux-name-check`, `aux-doc-samples`, a fixture verify and a clean-tree check.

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
