# troubleshooting — start from the error you are holding

An agent usually arrives with a message, not a task. Each section below is one
message this library actually emits: the exact fragment to search for, why it
happens, and the single line that clears it. The linked recipe has the full
workflow.

Every fragment is quoted verbatim from `utilities/*.nu` (window messages from
`scripts/win32.ps1`, which `utilities/win32.nu` raises unchanged). Nushell's own
parser messages and the one host-tool message are marked as such.

---

## Editing files

### `Could not find oldString`

**Why** — the edit anchor does not match the file byte for byte: CRLF vs LF, a
trailing space, or text retyped from a trimmed display. (This message comes
from the host's edit tool, not from this library — it is here because it is the
error that sends you to `edit-safely.nu`.)

**Fix** — copy the anchor from `aux-file-excerpt` instead of retyping it:

```nu
aux-file-excerpt <path> --line <n> --context 2
aux-file-excerpt <path> --pattern '<regex>' --context 3
```

The `text` field keeps leading whitespace. If the file contains CR, re-add the
`\r` the excerpt drops. See [`edit-safely.nu`](edit-safely.nu) §1–4.

### `backup already exists:`

**Why** — `aux-file-backup` never clobbers an existing `<path>.bak`; the old
backup may be the copy you actually need.

**Fix** — decide deliberately, then force:

```nu
aux-file-backup <path> --force   # or rename the existing .bak first
```

See [`edit-safely.nu`](edit-safely.nu) §5.

### `not a text file:`

**Why** — the bytes do not survive a lossy UTF-8 decode, so the file is binary
or in a non-UTF-8 encoding. `aux-grep`, `aux-file-excerpt` and `aux-log-parse`
refuse rather than return mojibake.

**Fix** — point the command at a text file, or convert the file to UTF-8 first:

```nu
pwsh -NoProfile -c "[IO.File]::WriteAllText('<path>',[IO.File]::ReadAllText('<path>'))"
```

### `refusing to transcode UTF-16 file:`

**Why** — `aux-file-normalize` preserves the encoding; rewriting a UTF-16 file
as UTF-8 would silently change every byte.

**Fix** — convert once, consciously, then normalize:

```nu
pwsh -NoProfile -c "[IO.File]::WriteAllText('<path>',[IO.File]::ReadAllText('<path>'))"
aux-file-normalize <path> lf
```

See [`edit-safely.nu`](edit-safely.nu) §6.

---

## Searching

### `invalid regex:`

**Why** — the pattern is a Nushell regex and did not compile; `(` , `[` or a
trailing `\` is the usual cause. `aux-grep`, `aux-grep-count`,
`aux-process-find` and `aux-file-excerpt --pattern` all validate up front.

**Fix** — quote it literally and escape metacharacters:

```nu
'' =~ '\(optional\)'          # prober: does the pattern compile?
aux-grep '<escaped-pattern>' <path> --ext [nu]
```

See [`find-things.nu`](find-things.nu) §5.

### `over --max-kb`

**Why** — the file is larger than the size cap (2048 KB by default), which
exists to catch a mistyped path that landed on a giant file. Full message:
`... is <n> KB, over --max-kb <cap>; pass --max-kb 0 to read it anyway`.

**Fix** — raise or remove the cap for that one call:

```nu
aux-grep '<pattern>' <path> --max-kb 0        # source tree — find-things.nu §5
aux-log-errors <path> --max-kb 0              # build log — logs.nu §6
```

### `unknown dialect`

**Why** — `--dialect` accepts only `engine`, `d` or `auto`, and the value is
matched case-sensitively (`D` is rejected).

**Fix** — use `auto` for a dub build; it runs both grammars and keeps the one
that matched more lines:

```nu
# skip-check
dub build o+e>| aux-log-errors --dialect auto
```

See [`logs.nu`](logs.nu) §1–2.

---

## Windows, menus and dialogs

### `invalid hwnd:`

**Why** — a window handle of `0` or below was passed: a placeholder was never
replaced, or a lookup returned nothing and `get 0.hwnd` gave null.

**Fix** — resolve the handle from a live window, never type one:

```nu
aux-window-list <pid> | where title =~ '<title-regex>' | get hwnd
```

See [`windows-observe.nu`](windows-observe.nu) §2.

### `no such window:`

**Why** — the handle is stale: the app restarted, the window closed, or the id
came from an earlier session. A handle is not an identity.

**Fix** — re-resolve it after every restart:

```nu
aux-window-list | where pid == <pid>
```

### `window is minimised:`

**Why** — a minimised window's DWM bounds lie far off-screen, so a capture
would be garbage; the screenshot refuses instead.

**Fix** — restore it first (focus un-minimises and is the only window command
that changes the desktop without `--yes`):

```nu
aux-window-focus <hwnd>
aux-window-screenshot <hwnd> <path/to/shot.png>
```

See [`windows-observe.nu`](windows-observe.nu) §3–4.

### `refusing to`

**Why** — the desktop gate. `aux-window-post`, `aux-menu-click`,
`aux-mouse-click` and `aux-dialog-accept` refuse a real send without consent,
and the refusal names the resolved target so you can see what you almost did.
The source line is `refusing to <phrase>`; after interpolation it reads, for a
post, `aux-window-post: refusing to post <hex> (<name>) to '<title>'
(pid <n>); re-run with --yes, or --dry-run to inspect`.

**Fix** — dry-run to inspect, then consent for exactly that call:

```nu
aux-window-post <hwnd> 0x111 1 0 --dry-run
aux-window-post <hwnd> 0x111 1 0 --yes
$env.AUX_ALLOW_DESKTOP_INPUT = '1'   # session-wide; only the exact string "1"
```

Note that a refusal can also be about the message id: a state-destroying id
needs `--any-msg --force`, not just `--yes`.

### `no dialog found`

**Why** — `aux-dialog-accept` found no visible `#32770` dialog for that pid: it
was already dismissed, it belongs to another process, or the "dialog" is an
in-app overlay rather than a Win32 modal.

**Fix** — list the real ones, then pick an index:

```nu
aux-dialog-list <pid>
aux-dialog-accept <pid> --index 0 --dry-run
```

See [`windows-observe.nu`](windows-observe.nu) §6.

---

## Processes and ports

### `port N was not listening within`

**Why** — `aux-wait-for-port` polled until the timeout and the port never
opened. Either the app is still starting, it crashed, or it bound a different
port or interface than the one polled.

**Fix** — check what is actually listening, then wait longer or poll the right
port:

```nu
aux-port-check <port>
aux-wait-for-port <port> --timeout 30 --interval 250
```

See [`app-lifecycle.nu`](app-lifecycle.nu) §2–3.

---

## Running commands

### `exit: -1` from `aux-run`

**Why** — `-1` is this library's timeout marker, not the program's own exit code:
`aux-run` killed the child after `--timeout` seconds and returned
`timed_out: true` with empty `stdout` and `stderr`.

**Fix** — branch on `timed_out` before reading stderr, then raise the cap:

```nu
# skip-check
let r = (aux-run ['cargo' 'build'] --timeout 300)
if $r.timed_out { error make { msg: $"still running after 300s: ($r.command | str join ' ')" } }
$r.stderr
```

See [`running-things.nu`](running-things.nu) §2.

### `doesn't have flag`

Nushell's parser (not this library) says:
``The `aux-ps` command doesn't have flag `-V`.``

**Why** — `aux-ps` takes the script's arguments as a rest list, but the command
line is parsed first: `-Verify` is read as a flag of `aux-ps`, abbreviated to
`-V`, and never reaches the script.

**Fix** — put `--` before any dash-prefixed script argument:

```nu
aux-ps <script.ps1> -- -Verify
```

See [`running-things.nu`](running-things.nu) §5.

---

## Checking docs and samples

### `unknown names:`

`aux-name-check --fail` raises
`aux-name-check: <n> unknown names: <name> at <file>:<line>; ...`.

**Why** — every whole token matching `\baux-[a-z0-9-]+\b` is expected to be a
catalogue command. Eight false positives this week were `aux-example-*` temp
directories and files: a fixture path in code read as a command name.

**Fix** — reserve the prefix: rename anything that is not a command (`example-*`,
`snippet-demo.ps1`), then re-run:

```nu
use ./mod.nu *
aux-name-check (glob 'snippets/*.nu') --fail
```

Comments are skipped by the scan, so an `aux-example-...` note in a `#` line is
safe; only code is checked.

See [`verifying-things.nu`](verifying-things.nu) §4.

### `aux-nu-check` reports `[]` on a name that is not a command

**Why** — `nu --ide-check` reports syntax only. A bare unknown name is a valid
*external command* to the parser, so `aux-grep-countt` or `definitely-not-a-command`
produces no diagnostic at all; the block parses clean and fails when run.

**Fix** — run the code; a clean parse is not proof:

```nu
# skip-check
nu --no-config-file -c 'definitely-not-a-command --flag'   # fails at runtime
aux-doc-samples ['snippets/troubleshooting.md']            # runs the fenced nu blocks
```

Use `aux-name-check` for `aux-` names specifically, and `aux-catalog-check` for
INDEX↔commands drift — neither proves a sample's spelling.

See [`verifying-things.nu`](verifying-things.nu) §1.

### `skip: placeholder` / `skip: bare ...`

**Why** — `aux-doc-samples` refuses to run incomplete samples. Four rules, and
the report names the one that hit: `# skip-check`, an angle-bracket placeholder
such as `<path>`, a line whose trimmed content is exactly `...`, or a line
ending in `…`.

**Fix** — mark a *deliberate* skip with `# skip-check` (reported as
`skip: # skip-check`). For an accidental skip, fix the placeholders until the
block runs. The ellipsis rules read the raw line: `print ...` and
`print "done…"` do NOT skip, because the line is not exactly `...` and does not
end in `…`.

See [`verifying-things.nu`](verifying-things.nu) §4.

### `blocks failed; first:`

`aux-doc-samples --fail` raises
`aux-doc-samples: <n> of <m> blocks failed; first: <file> block <k>`.

**Why** — each block runs as `nu --no-config-file -c <code>` **from the
repository root**, not the Markdown file's directory, and with no user config:
relative paths resolve from the root, aliases and custom commands from your
profile do not exist, and no module is imported. A block that calls an `aux-`
command without its own `use ./mod.nu *` fails with Nushell's
``Command `aux-name-check` not found`` — the name is fine, the import is missing.

**Fix** — use repository-root-relative paths (or `path self` / `$env.FILE_PWD`
inside the sample), import the module in the block that needs it, drop profile
aliases, and read the failing block's detail:

```nu
# skip-check
aux-doc-samples ['<file>.md'] | get results | where status == 'fail'
```

A `timeout after 60s` detail means the sample hung, not that it was wrong.

See [`verifying-things.nu`](verifying-things.nu) §6.

---

## Screenshots and baselines

### `candidate is empty:`

**Why** — the capture wrote a 0-byte file, usually because the renderer was
headless (dummy renderer) or the window had no content at capture time.
Accepting it would replace a good golden image with nothing.

**Fix** — re-capture with a real renderer, and always dry-run the accept:

```nu
aux-shot-accept <baseline.png> <candidate.png> --dry-run
```

See [`visual.nu`](visual.nu) §4.

### `candidate is not a PNG:`

**Why** — the file does not start with the PNG signature, whatever its
extension says: it is a JPEG, a placeholder, or a truncated capture.

**Fix** — point at the real capture; `aux-window-screenshot` always writes PNG:

```nu
aux-window-screenshot <hwnd> <candidate.png>
```

### `magick not found`

**Why** — `aux-shot-diff` shells out to ImageMagick's `magick compare`; capture
and accept work without it, diff does not.

**Fix** — install it, or skip the diff:

```nu
# skip-check
winget install ImageMagick.ImageMagick.Q16-HDRI
aux-deps-check --only [screenshot]
```
