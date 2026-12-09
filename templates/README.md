# Templates

Starter files for adding a command or a command family. Copy, rename, adapt —
do not edit in place.

| Template | Copy to | For |
| --- | --- | --- |
| `module.nu.tmpl` | `utilities/<group>.nu` | a pure-Nushell group module: private helper + two exported commands |
| `check-command.nu.tmpl` | `utilities/<group>.nu` | a validation command: findings as data, `--fail` gate, `skipped` rows, documented limits |
| `module-powershell.nu.tmpl` | `utilities/<group>.nu` | a module that wraps a `scripts/<group>.ps1`: `ps-exe`, ASCII-JSON boundary, first-stderr-line rule, `--dry-run` action |
| `test.nu.tmpl` | `tests/<group>_test.nu` | the matching test: exact assert, `assert-raises --match`, `$env.TEMP` fixture; its `REPLACE_ME` import/command fail until adapted |
| `index-row.md` | one row in `INDEX.md` | the catalogue row shape and its backtick / pipe rules |
| `doc-section.md.tmpl` | one section in `AGENTS.md` | prose for a new command family: bullets, example, pitfall |

## Why the `.tmpl` suffix

A copyable template is not live code. `test.nu.tmpl` deliberately imports
`../utilities/REPLACE_ME.nu`, which does not exist, so an unadapted copy fails
loudly; the module starters deliberately export placeholder command names that
are not in `INDEX.md`. Neither can pass a checker in place, and neither should:
they are scaffolds, and the checks belong on the copy.

The `.tmpl` suffix carries that contract. `aux-nu-check` globs `templates/*.nu`,
`aux-name-check` treats `.nu` files and `.md` code fences as live references,
and `check.ps1` scans every shipped `.nu`; none of them see a `.tmpl`. The
starter is checked in walkthrough step 1, immediately after it is copied to
`utilities/<group>.nu`, and the test in step 4 after it is copied and renamed.
Renaming is part of copying: a `.tmpl` that stays in `templates/` is never
mistaken for a command or executed as a test.

`index-row.md` stays `.md` because it is Markdown prose with a fenced
`markdown` example, not Nushell; it contains no live code fence for the checkers
to read.

`utilities/_template.nu` is the module template that the live tree already
carries; keep it in step with `module.nu.tmpl` and point it here instead of
duplicating prose.

Use `module.nu.tmpl` for commands written in Nushell. Use
`check-command.nu.tmpl` when the command's job is verification rather than
transformation: it returns findings, skips unreadable input as counted rows,
and only raises with `--fail`. Use `module-powershell.nu.tmpl` only when the
group needs a `scripts/*.ps1` backend — the two modules that do today are
`win32.nu` and `process.nu`. `port.nu` and `log.nu` spawn a System32 tool or
read text directly, so they are pure Nushell.

## Order of operations

**[`WALKTHROUGH.md`](WALKTHROUGH.md) is the full, ordered procedure** — every
step with the command to run and the check that proves it. In brief:

1. **Module** — copy `module.nu.tmpl`, `check-command.nu.tmpl` or
   `module-powershell.nu.tmpl` to `utilities/<group>.nu` and adapt it.
2. **Register** — add `export use <group>.nu *` to `utilities/mod.nu`.
   Without it the file is not loaded; `tests/invariants_test.nu` fails if an
   exported module is unregistered.
3. **INDEX row** — add one row per exported command in `INDEX.md`, following
   `index-row.md`. `aux-catalog-check` verifies the bijection; run it straight
   away.
4. **Test** — copy `test.nu.tmpl` to `tests/<group>_test.nu` (drop `.tmpl`, and
   a hyphen in the module name becomes an underscore) and reference the new
   commands. Invariants require the file to exist.
5. **Run** — `aux-nu-check` on the module and test, then `nu tests/run-tests.nu`,
   `nu tests/invariants_test.nu`, and `aux-catalog-check`.

## Critical constraint: never place a template under `tests/` or `utilities/`

Only these directories hold executable/suite code. A template dropped there
breaks the suite:

- `tests/` is globbed as `tests/**/*_test.nu` by `tests/run-tests.nu`. A
  `*_test.nu` there would be **executed** as a real test.
- `utilities/*.nu` is enumerated by `tests/invariants_test.nu` as **modules**.
  Every file except `mod.nu`, `internal.nu` and `_template.nu` must export
  `aux-` commands, be registered in `utilities/mod.nu`, and have a test. A
  template placed there would be counted as a broken module.

That is why the copyable files live in `templates/`: it is outside both globs,
so the suite never sees them. Code-bearing starters carry the `.tmpl` suffix for
the same reason — `templates/test.nu.tmpl` is not a `_test.nu` file and does not
parse in place, and it must be **copied to `tests/<group>_test.nu` and renamed**
when used.

`utilities/_template.nu` is the single allowed exception: it lives in
`utilities/` but exports nothing, so `invariants_test.nu` excludes it and it is
not registered in `utilities/mod.nu`.
