# troubleshooting — start from the error you are holding

An agent usually arrives with a message, not a task. Each section below is one
message this library actually emits: the exact fragment to search for, why it
happens, and the single line that clears it. The linked recipe has the full
workflow.

Every fragment is quoted verbatim from `utilities/*.nu` (window messages from
`scripts/win32.ps1`, which `utilities/win32.nu` raises unchanged). The one
exception is marked.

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
winget install ImageMagick.ImageMagick.Q16-HDRI
aux-deps-check --only [screenshot]
```
