# Templates

Starter files for adding a command or a command family. Copy, rename, adapt —
do not edit in place.

| Template | Copy to | For |
| --- | --- | --- |
| `module.nu` | `utilities/<group>.nu` | a pure-Nushell group module: private helper + two exported commands |
| `check-command.nu` | `utilities/<group>.nu` | a validation command: findings as data, `--fail` gate, `skipped` rows, documented limits |
| `module-powershell.nu` | `utilities/<group>.nu` | a module that wraps a `scripts/<group>.ps1`: `ps-exe`, ASCII-JSON boundary, first-stderr-line rule, `--dry-run` action |
| `test.nu` | `tests/<group>_test.nu` | the matching test: exact assert, `assert-raises --match`, `$env.TEMP` fixture; its `REPLACE_ME` import/command fail until adapted |
| `index-row.md` | one row in `INDEX.md` | the catalogue row shape and its backtick / pipe rules |
| `doc-section.md` | one section in `AGENTS.md` | prose for a new command family: bullets, example, pitfall |

`utilities/_template.nu` is the module template that the live tree already
carries; keep it in step with `module.nu` and point it here instead of
duplicating prose.

Use `module.nu` for commands written in Nushell. Use `check-command.nu` when
the command's job is verification rather than transformation: it returns
findings, skips unreadable input as counted rows, and only raises with `--fail`.
Use `module-powershell.nu` only when the group needs a `scripts/*.ps1` backend
— the two modules that do today are `win32.nu` and `process.nu`. `port.nu` and
`log.nu` spawn a System32 tool or read text directly, so they are pure Nushell.

## Order of operations

**[`WALKTHROUGH.md`](WALKTHROUGH.md) is the full, ordered procedure** — every
step with the command to run and the check that proves it. In brief:

1. **Module** — copy `module.nu`, `check-command.nu` or
   `module-powershell.nu` to `utilities/<group>.nu` and adapt it.
2. **Register** — add `export use <group>.nu *` to `utilities/mod.nu`.
   Without it the file is not loaded; `tests/invariants_test.nu` fails if an
   exported module is unregistered.
3. **INDEX row** — add one row per exported command in `INDEX.md`, following
   `index-row.md`. `aux-catalog-check` verifies the bijection; run it straight
   away.
4. **Test** — copy `test.nu` to `tests/<group>_test.nu` (hyphen -> underscore)
   and reference the new commands. Invariants require the file to exist.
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
so the suite never sees them. `templates/test.nu` is named without a `_test`
suffix for the same reason, and must be **renamed** when copied into `tests/`.

`utilities/_template.nu` is the single allowed exception: it lives in
`utilities/` but exports nothing, so `invariants_test.nu` excludes it and it is
not registered in `utilities/mod.nu`.
