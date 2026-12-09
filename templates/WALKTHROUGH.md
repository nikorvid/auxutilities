# Walkthrough — adding a command

The exact order matters: each step is checked by the next tool, so a mistake is
caught before it compounds. Run every command from the repository root.

Three starting points:

- **Pure Nushell command** — copy `templates/module.nu.tmpl`.
- **PowerShell-backed command** — copy `templates/module-powershell.nu.tmpl` and add
  a `scripts/<group>.ps1` that prints ASCII JSON.
- **Validation command** — copy `templates/check-command.nu.tmpl`. It returns
  findings as data instead of raising, skips unreadable input as counted rows,
  and adds `--fail` for the gate.

The rest of the steps are identical.

---

## 1. Create the module

```nu
# pure Nushell
cp templates/module.nu.tmpl utilities/<group>.nu

# validation command (findings as data + --fail gate)
cp templates/check-command.nu.tmpl utilities/<group>.nu

# PowerShell-backed
cp templates/module-powershell.nu.tmpl utilities/<group>.nu
# and create scripts/<group>.ps1 beside the existing backends
```

Edit the copy: rename the commands to `aux-<verb>-<noun>`, keep the `#` doc
comment with `# # Example`, and keep private helpers unprefixed.

**Check** — the file parses:

```nu
nu -c "use ./mod.nu *; aux-nu-check [utilities/<group>.nu]"
```

Expect an empty list (`empty list`). `aux-nu-check` wraps `nu --ide-check`,
drops its `hint` lines, and returns one `{file, severity, message, start, end}`
record per diagnostic; a `severity: Error` record means the module has a syntax
error or an import that does not resolve. This checks the file by path, so it
works before the module is registered — passing here proves the file parses,
not that it is loaded.

## 2. Register it in `utilities/mod.nu`

Add one line, keeping the file alphabetical:

```nu
export use <group>.nu *
```

> **Do not skip this step.** A module file on disk is not a command. Until the
> `export use` line is in `utilities/mod.nu`, `scope commands` cannot see the
> new command, `use ./mod.nu *` users do not get it, and
> `tests/invariants_test.nu` reports the module as unregistered. The step 1
> check still passes, because parsing a file is not loading it.

**Check** — the command is exported and carries the `aux-` prefix:

```nu
nu -c "use ./mod.nu *; scope commands | where name == 'aux-<verb>-<noun>' | select name description"
```

The row must appear. A missing row means the `export use` line is typo'd or the
module did not parse. The summary lives in `description`; this Nushell's
`scope commands` has no `usage` column, and selecting one fails the check with
`column 'usage' is missing`.

`./mod.nu` here is the repo-root module that re-exports `utilities/`, so this
check loads the same commands a user gets. Run it from the repository root.

## 3. Add the INDEX row

One row per **exported** command, in the `## Commands` table of `INDEX.md`.
Follow `templates/index-row.md`.

**Check** — the catalogue parses the row and agrees with the live signature:

```nu
nu -c "use ./mod.nu *; aux-catalog | where command == 'aux-<verb>-<noun>' | select command module signature"
```

The `signature` must be the command's own `[...]` parameter list, not `def`
and not the name. Add one row per exported command: a module with two commands
needs two rows, and the single-command check above proves only one of them.

> **INDEX has no return-type column.** The cell is the parameter list only;
> `aux-catalog-check` compares names and parameters, not what a command
> returns. For a check command, the row contract (`{file, line, kind, message}`
> and the possible `kind` values) belongs in the doc comment and in its test.
> Do not write `list<record>` in the signature cell — it is not a parameter.

**Check** — compare the whole row set against the live commands immediately:

```nu
nu -c "use ./mod.nu *; aux-catalog-check"
```

Expect an empty list (`empty list`). This is the cheap check that catches a
missing row, an extra row, an incomplete row, a duplicate export, or a
signature that does not match the loaded command — including a module you
forgot to register, whose live command is absent while its INDEX row exists.
Do not continue until it is empty; a later step running it again is not a
substitute for fixing the row now.

If this is a new command family, also add an `AGENTS.md` section from
`templates/doc-section.md.tmpl`. Nothing checks it, but `AGENTS.md` is the prose an
agent actually reads.

> **Failure mode — a `|` inside the signature cell.** The table parser splits
> the row on `|`, so a union type (`int | string`) or a pipe in a default
> silently produces extra columns, shifts the row, and makes `aux-catalog-check`
> fail with a confusing "unknown command". Write `any` (or widen the type)
> instead, and never put `|` in the cell.

## 4. Write the test

```nu
cp templates/test.nu.tmpl tests/<group>_test.nu
```

The `.tmpl` suffix is dropped at copy time. A template left in `templates/` is
not live code: `.tmpl` files are excluded from `aux-nu-check` and
`aux-name-check`, which is why the scaffold's deliberately missing
`REPLACE_ME` import never has to parse in place. See `templates/README.md`.

A hyphen in the module name becomes an underscore: `utilities/dev-env.nu` is
tested by `tests/dev_env_test.nu`.

The template starts with two placeholders, `use ../utilities/REPLACE_ME.nu *`
and a call to `REPLACE_ME`, and **deliberately fails until you replace both**.
A green run therefore proves the file is wired to your module, not to the
example. The import is relative to the test file, so it must be
`../utilities/<group>.nu` — not `use <group>.nu` (the repo root is not on the
test's module path) and not `../mod.nu` (the aggregator resolves even when your
module is unregistered, which hides the mistake).

Reference every new command **name** in executable code — a mention in a
comment does not count, because `tests/invariants_test.nu` strips comment lines
before scanning. Each exported command needs at least one reference, and
`aux-grep` does not cover `aux-grep-count`: the scan splits on non-command
characters.

> **Validation command?** `templates/test.nu.tmpl` carries a commented checker
> section. Uncomment it and replace `REPLACE_CHECK`: assert the finding rows as
> data, assert a missing or unreadable input is a `kind == 'skipped'` row,
> assert `--fail` raises one line on the same input that produced a finding,
> and assert `--fail` does **not** raise when the only rows are skips. A
> clean-case-only test passes a checker that never reports anything; a
> findings-only test passes one that turns a skip into a false failure.

**Check** — the module and its test both parse:

```nu
nu -c "use ./mod.nu *; aux-nu-check [utilities/<group>.nu tests/<group>_test.nu]"
```

An empty list is clean. A test typo that nu would only report when the file
runs shows up here first, as a record naming the file and the message.

**Check** — run just this file while iterating:

```nu
nu tests/<group>_test.nu
```

It must exit 0. The assert helpers print nothing on success, so a silent exit 0
is correct for a single file.

> **Failure mode — a template placed under `tests/` or `utilities/`.**
> `tests/run-tests.nu` globs `tests/**/*_test.nu` and **executes** every match,
> so a `*_test.nu` template dropped there runs as a real test. And
> `tests/invariants_test.nu` treats every `utilities/*.nu` (except `mod.nu`,
> `internal.nu`, `_template.nu`) as a **module**, so a stray template there is
> counted as an unregistered module with no test and fails the suite. Keep
> copyable files in `templates/` and rename (`test.nu.tmpl` → `<group>_test.nu`)
> at copy time.

## 5. Run the full suite

```nu
nu tests/run-tests.nu
```

**Check** — the summary line ends with `0 failed` and every file is `PASS` or
`SKIP`. `PASS (silent)` is normal, not suspicious: the assert helpers print
nothing on success, so most files are silent. The runner only fails when *all*
passing files printed nothing.

## 6. Run the invariants test

```nu
nu tests/invariants_test.nu
```

**Check** — it prints `invariants ok: <n> commands, <m> modules` and exits 0.
This is what proves the module is registered, the test file exists, every
export is `aux-`-prefixed, and every command is named by a test.

Read the two numbers as a delta from a run before you started:

- `<m>` counts **modules**, one per `utilities/*.nu` file that exports a
  command (excluding `mod.nu`, `internal.nu` and `_template.nu`). Adding one
  module raises it by exactly **1**, however many commands the module holds. If
  it did not change, the test filename does not mirror the module
  (`sizes.nu` -> `sizes_test.nu`, `dev-env.nu` -> `dev_env_test.nu`).
- `<n>` counts **commands**. It rises by the number of commands your module
  exports. If it did not change, the module exported nothing (a `def` without
  `export` stays private).

## 7. Run the catalogue check (final)

You already ran this after the INDEX row in step 3; run it again after any
later edit, because it is the only check that compares every row and every
loaded command in both directions.

```nu
nu -c "use ./mod.nu *; aux-catalog-check"
```

**Check** — it prints an empty list (`empty list`) and exits 0. Any finding means
`INDEX.md` and the live commands have drifted: a missing row, a duplicate
export, an incomplete row, or a signature that does not match exactly.

## 8. Commit

```nu
git add utilities/<group>.nu tests/<group>_test.nu INDEX.md
# plus AGENTS.md if you added a family section from templates/doc-section.md.tmpl
git commit -m "add aux-<verb>-<noun>"
```

Then optionally the pre-push gate:

```nu
# skip-check: the full gate (suite + examples + checks) exceeds the 60s sample limit
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/check.ps1
```

---

## Quick reference

| Step | Command | Proof it worked |
| --- | --- | --- |
| 1. Module | `nu -c "use ./mod.nu *; aux-nu-check [utilities/<group>.nu]"` | empty list |
| 2. Register | `nu -c "use ./mod.nu *; scope commands \| where name == 'aux-x' \| select name description"` | one row |
| 3. INDEX | `aux-catalog \| where command == 'aux-x'` then `aux-catalog-check` | row with full signature; empty list |
| 4. Test | `aux-nu-check [utilities/<group>.nu tests/<group>_test.nu]`, then `nu tests/<group>_test.nu` | empty list; exit 0 (silent) |
| 5. Suite | `nu tests/run-tests.nu` | `0 failed` |
| 6. Invariants | `nu tests/invariants_test.nu` | `invariants ok: ...` |
| 7. Catalogue | `aux-catalog-check` | empty result |
| 8. Commit | `git commit` | clean tree after `scripts/check.ps1` |
