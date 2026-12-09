# docs/

Design and history for the library. The command surface lives elsewhere:
`INDEX.md` is the catalogue, `AGENTS.md` the per-command notes, and the root
`README.md` the layout and quick start.

| File | What it is | Read it when |
| --- | --- | --- |
| [`architecture.md`](architecture.md) | Module map, load path, safety conventions, what the test suite enforces and what it cannot, and where a change belongs. | Before adding or moving a command, or when deciding whether a rule is convention or enforced. |
| [`audit-2026-12.md`](audit-2026-12.md) | The 15-agent, three-round review: what was broken, what the fixes broke, and the remaining spec backlog. | Before re-fixing something that looks wrong — it may already have a documented cause — or when picking up backlog work. |
| [`agent-session.svg`](agent-session.svg) | Diagram of how an agent loads the library and uses it in a session. | First contact with the repo, or when explaining the design to someone else. |

## Who reads what

- **New to the repo** — root `README.md` first, then `agent-session.svg`, then
  `architecture.md`.
- **Adding or changing a command** — `architecture.md` ("Where to add code"),
  `templates/`, then `INDEX.md` and `AGENTS.md`.
- **Reviewing a command's behaviour** — `AGENTS.md` for the contract,
  `architecture.md` for the safety rules, and the audit entry if the command was
  touched by a round.
- **Picking up remaining work** — the backlog at the end of `audit-2026-12.md`;
  check `INDEX.md` for whether an item has since landed.

History is kept in place rather than rewritten: the audit records superseded
designs (for example the removed native core) so the same dead end is not
revisited.
