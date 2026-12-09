# INDEX.md row template

`INDEX.md` has one row per exported command, in the `## Commands` table. Copy
the row below and replace the placeholders.

```markdown
| `aux-format-bytes` | `utilities/sizes.nu` | `[bytes: int, --binary]` | Format a byte count as `1.54 kB`; `--binary` switches to KiB. |
```

## Columns

1. **Command** — the exact exported name, in backticks, including the `aux-`
   prefix.
2. **Module** — the file that exports it, as a repo-relative path in backticks,
   e.g. `` `utilities/sizes.nu` ``. Never a bare filename.
3. **Signature** — the command's own `[...]` parameter list, in backticks.
4. **Description** — one sentence, one line, ending with a period. Say what it
   returns, not how it is implemented.

## Signature cell rules

- The cell holds the parameter list only: no command name, no `def`.
- Required parameters are `name: type`; optional ones are `name?: type`.
- Defaults use `=`: `--timeout: int = 30`.
- Switches are written `--flag` with **no** type annotation.
- A rest parameter is `...args: any`.

## The one lethal rule

A literal `|` is illegal anywhere in the signature cell. The table parser splits
the row on `|`, so a union type such as `int | string` silently becomes two
columns and the whole row shifts. Write `any` instead, or widen the type.

| Bad signature cell | Why it breaks | Write instead |
| --- | --- | --- |
| `` `[port: int \| string]` `` | row splits into extra columns | `` `[port: any]` `` |
| `` `[value: string = "a|b"]` `` | default contains a pipe | use a different default |
| `` `[--only: list<string> = []]` `` | valid — no pipe | keep it |

Backtick every cell value, including the signature, so `*`, `[`, `]` and `?`
render literally.

After editing, run `nu tests/invariants_test.nu`: `aux-catalog-check` compares
the INDEX rows with the live commands (bijection, full signature) and fails on
drift.
