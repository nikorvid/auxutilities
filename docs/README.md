# docs/

Design and history for the library. The command surface lives elsewhere:
`INDEX.md` is the catalogue, `AGENTS.md` the per-command notes, and the root
`README.md` the layout and quick start.

| File | What it is | Read it when |
| --- | --- | --- |
| [`architecture.md`](architecture.md) | Module map, load path, safety conventions, what the test suite enforces and what it cannot, and where a change belongs. | Before adding or moving a command, or when deciding whether a rule is convention or enforced. |
| [`audit-2026-12.md`](audit-2026-12.md) | The 15-agent, three-round review: what was broken, what the fixes broke, and the remaining spec backlog. | Before re-fixing something that looks wrong — it may already have a documented cause — or when picking up backlog work. |
| [`agent-session.svg`](agent-session.svg) | Diagram of how an agent loads the library and uses it in a session. | First contact with the repo, or when explaining the design to someone else. |

## Outside this directory

The command surface has more entry points than the design docs above:

- [`tests/run-tests.nu`](../tests/run-tests.nu) — the whole suite in one command;
  `../scripts/check.ps1` is the pre-push gate: the suite, the examples, and the
  `catalogue`, `syntax`, `names` and `samples` checks, plus a clean tree.
- [`examples/run-all.nu`](../examples/run-all.nu) — runs every example script;
  [`examples/README.md`](../examples/README.md) lists them by command family.
- [`snippets/README.md`](../snippets/README.md) — task → command recipes, the
  fastest route when you know the task but not the command name.
- [`templates/WALKTHROUGH.md`](../templates/WALKTHROUGH.md) — adding a command,
  end to end, from module file to INDEX row and test.

## Who reads what

- **New to the repo** — root `README.md` first, then `agent-session.svg`, then
  `architecture.md`.
- **Adding or changing a command** — `architecture.md` ("Where to add code"),
  `templates/` (start with [`templates/WALKTHROUGH.md`](../templates/WALKTHROUGH.md)),
  then `INDEX.md` and `AGENTS.md`.
- **Reviewing a command's behaviour** — `AGENTS.md` for the contract,
  `architecture.md` for the safety rules, and the audit entry if the command was
  touched by a round.
- **Picking up remaining work** — the backlog at the end of `audit-2026-12.md`;
  check `INDEX.md` for whether an item has since landed.

## Repository map

```
auxutilities/
├── mod.nu                 the use ... * entry point (re-exports utilities/)
├── INDEX.md               command catalogue an agent should read first
├── AGENTS.md              per-command contract notes and machine conventions
├── SKILL.md               skill body; points at INDEX.md and the docs
├── README.md              layout, quick start, how to add a command
├── DEPENDENCIES.md        external tools, install steps, Windows caveats
├── LICENSE                MIT
├── docs/                  this directory: architecture, audit, session diagram
├── utilities/             one module per command group + internal.nu helpers
├── scripts/               PowerShell backends (win32, process) and tooling
│                          (make-fixtures.ps1, check.ps1)
├── tests/                 run-tests.nu, one *_test.nu per module, fixtures/
├── examples/              runnable scripts per command family; run-all.nu
├── snippets/              task → command recipes (start here when you know the
│                          task but not the command)
└── templates/             starters for a module/test/INDEX row/doc section,
                           plus WALKTHROUGH.md (end-to-end add-a-command)
```

Every directory above has its own `README.md`, except `docs/`, which is this file.

History is kept in place rather than rewritten: the audit records superseded
designs (for example the removed native core) so the same dead end is not
revisited.
