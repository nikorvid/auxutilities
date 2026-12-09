#!/usr/bin/env nu

# windows-observe.nu — see a UI without driving it: list windows, resolve an
# hwnd, capture it, and plan a message with --dry-run.
#
# Copy a line into a REPL, or run the whole file. The live part lists windows
# and, when a fixture is present, captures it and plans a WM_NULL; it never
# focuses, clicks or sends a message.
#     nu snippets/windows-observe.nu
#
# Lines containing <placeholders> are commented out: edit, then uncomment.
#
# The commands come from ../mod.nu. In a bare REPL:
#     use C:\workspace2\auxutilities\mod.nu *

use ../mod.nu *

# ============================================================
# --- 1. list what is on screen
# ============================================================
# Visible top-level windows only. This is the safe default: hidden helper
# windows are not shown, and nothing is focused or activated by listing.
aux-window-list | select hwnd pid title class | first 5

# Every window, including hidden helpers, for one process:
# aux-window-list <pid> --all | select hwnd title class visible
print (aux-window-list | length)

# ============================================================
# --- 2. resolve an hwnd by title or pid
# ============================================================
# Titles are matched with a regex; `get hwnd` turns the hit into the int every
# other window command takes. There may be several matches: pick one.
# aux-window-list <pid> | where title =~ '<title-regex>' | get hwnd
let titled = (aux-window-list | where { |w| not ($w.title | is-empty) })
print ($titled | select hwnd pid title | first 3)

# Which windows belong to a process tree:
# aux-window-list <pid> | group-by pid | transpose pid windows

# ============================================================
# --- 3. focus it (optional — this one changes the desktop)
# ============================================================
# Focus raises the window and tries to foreground it; it returns OK, or RAISED
# when Windows' foreground lock refuses and it only lifted the z-order. Unlike
# clicks and posts there is no --dry-run: use it only when you need the window
# visible, not to inspect it.
# aux-window-focus <hwnd>

# ============================================================
# --- 4. capture it without activating it
# ============================================================
# DWM extended frame bounds exclude the shadow, so neighbouring windows do not
# leak in. A minimised window is refused rather than captured as garbage.
# aux-window-screenshot <hwnd> <path/to/shot.png>

# ============================================================
# --- 5. plan a message, send nothing
# ============================================================
# --dry-run resolves the target and validates the id, then returns
# {action, target, planned, sent}; a real post additionally needs --yes (or
# AUX_ALLOW_DESKTOP_INPUT=1), and non-allowlisted ids need --any-msg.
# aux-window-post <hwnd> 0 --dry-run
# aux-window-post <hwnd> 0x10 --any-msg --force --dry-run   # WM_CLOSE plan

# Live demo, when the self-closing fixture from examples/05-windows.nu is up:
let wins = (aux-window-list | where { |w| $w.title == 'auxutilities example window' })
if ($wins | is-empty) {
  print 'no fixture window (start examples/05-windows.nu); list above is live'
} else {
  let hwnd = ($wins | get 0.hwnd)
  let shot = ($env.TEMP | path join 'observe-shot.png')
  aux-window-screenshot $hwnd $shot | print
  aux-window-post $hwnd 0 --dry-run | print
  if ($shot | path exists) { rm $shot }
}

# ============================================================
# --- 6. before you act on an hwnd
# ============================================================
# - An hwnd is a handle, not an identity: re-resolve it after the app restarts.
# - A modal dialog blocks the main window; find it with aux-dialog-list <pid>
#   and dismiss it with aux-dialog-accept <pid> --dry-run first.
# - Menu items are clicked by path with aux-menu-click <hwnd> '<File>Open>Save';
#   dry-run it to see the resolved target.
