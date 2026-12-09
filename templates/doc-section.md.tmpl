# AGENTS.md section template

`AGENTS.md` gets one section per command *family* — not per command. Copy this
shape when a new module adds a group of related commands.

```markdown
## Sizes

- `aux-format-bytes <bytes> [--binary]` returns a compact string (`1.54 kB`);
  `--binary` switches to 1024-based units.
- `aux-parse-size <text>` returns a byte count (`int`); the suffix is
  case-insensitive and spaces are ignored.
- Both reject a negative or unrecognised value with a message that names the
  input, rather than returning a zero.

```nu
aux-format-bytes 1536              # 1.54 kB
aux-format-bytes 1536 --binary     # 1.5 KiB
aux-parse-size "1.5 MB"            # 1500000
```

Pitfall: units are 1000-based by default. Do not assume `aux-parse-size` accepts
`KiB`; it accepts only the units `aux-format-bytes` emits without `--binary`.
```

## Rules

- **Heading** — `## <Family>` matches the module's subject, not the filename.
- **Bullets** — one per exported command, in the same order as `INDEX.md`. Give
  the call shape first, then what it returns and the flag that changes it.
- **Worked example** — one fenced `nu` block for the whole family, with a
  trailing comment per line showing the result. Keep it runnable.
- **One pitfall** — exactly one short paragraph starting `Pitfall:`. Say the
  thing that will actually bite: a unit convention, a path scope, a blocking
  call, a locale-dependent parse.
- Prose here is the explanation agents need; `INDEX.md` stays terse. Do not
  duplicate the signature table.
