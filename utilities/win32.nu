# Win32 helpers backed by scripts/win32.ps1.

use internal.nu [ps-exe]

const win32_ps1 = (path self | path dirname | path join '..' 'scripts' 'win32.ps1')

# Run win32.ps1 and raise on a non-zero exit.
#
# Only the first stderr line is used: the rest is PowerShell's call-site
# bracket, which buries the actual reason.
#
# `--extra-env` passes values through the environment rather than argv, because
# a non-ASCII command-line argument is mangled on the way through the native
# command line.
def run-win32 [args: list<any>, --extra-env: record = {}] {
  let exe = (ps-exe)
  let result = (with-env $extra_env {
      ^$exe -NoProfile -ExecutionPolicy Bypass -File $win32_ps1 ...$args | complete
    })
  if $result.exit_code != 0 {
    let why = (($result.stderr | default '') | str trim | lines | first | default null)
    error make {
      msg: (if $why == null { $"win32 helper exited ($result.exit_code)" } else { $why })
    }
  }
  $result.stdout | str trim
}

# Screenshot a native window using DWM extended frame bounds (excludes shadow).
#
# The PNG is written beside the target and renamed into place, so an existing
# screenshot is never truncated. Raises on a minimised window, whose bounds
# lie far off-screen, and on any failure to write the file.
#
# # Example
# > aux-window-screenshot 12345 'C:\temp\window.png'
export def aux-window-screenshot [hwnd: int, path: string] {
  run-win32 ['-Action' 'Screenshot' '-Hwnd' $hwnd] --extra-env { AUX_PATH: $path }
}

# Click a Win32 menu item by path, e.g. "File>Open", without a mouse.
#
# Item text is matched exactly after stripping `&` mnemonics and a trailing
# ellipsis; an ambiguous or missing item raises with the available labels,
# instead of firing the first substring match.
#
# Returns `{action, target, planned, sent}` where `target` is
# `{hwnd, pid, title, class}` and `planned` is `{path, item_id, text}`.
# `--dry-run` resolves the label and returns `sent: false` without posting.
# A real click needs `--yes` or `AUX_ALLOW_DESKTOP_INPUT=1`.
#
# # Example
# > aux-menu-click 12345 'File>Open' --dry-run
export def aux-menu-click [hwnd: int, item: string, --yes, --dry-run] {
  let psargs = ['-Action' 'MenuClick' '-Hwnd' $hwnd]
  let psargs = (if $dry_run { $psargs | append '-DryRun' } else { $psargs })
  let psargs = (if $yes { $psargs | append '-Yes' } else { $psargs })
  run-win32 $psargs --extra-env { AUX_ITEM: $item } | from json
}

# List top-level windows as {hwnd, pid, title, class, visible} records.
# Without a pid this lists visible windows only; pass --all for every one.
#
# # Example
# > aux-window-list | where title =~ 'Chrome'
export def aux-window-list [process_id?: int, --all] {
  let psargs = ['-Action' 'Windows' '-ProcessId' ($process_id | default 0)]
  let psargs = (if $all { $psargs | append '-All' } else { $psargs })
  run-win32 $psargs | from json | sort-by pid hwnd
}

# Raise a window and try to send it to the foreground.
# Returns "OK" when it is foreground, "RAISED" when Windows refused the
# foreground lock but the window was lifted in the z-order; raises when neither
# happened.
#
# # Example
# > aux-window-focus 12345
export def aux-window-focus [hwnd: int] {
  run-win32 ['-Action' 'Focus' '-Hwnd' $hwnd]
}

# Post a raw Windows message to a window (WM_COMMAND 0x111, WM_KEYDOWN 0x100 ...).
#
# This can close a window or press a button in any app, so resolve the hwnd
# with aux-window-list first. The default policy allows only WM_NULL (0),
# WM_COMMAND (0x111) and WM_KEYDOWN/UP (0x100/0x101); anything else needs
# `--any-msg`. Messages that destroy window state — WM_CLOSE (0x10),
# WM_QUERYENDSESSION (0x11), WM_SYSCOMMAND (0x112), SC_CLOSE (0xF060) — need
# `--any-msg --force`.
#
# Returns `{action, target, planned, sent}` where `target` is
# `{hwnd, pid, title, class}` and `planned` is `{msg, name, w, l, policy}` with
# `policy` one of `default`, `any-msg`, `force`. `--dry-run` validates the hwnd
# and the policy, then returns `sent: false` without posting. A real post needs
# `--yes` or `AUX_ALLOW_DESKTOP_INPUT=1`.
#
# # Example
# > aux-window-post 12345 0x111 1 0
# > aux-window-post 12345 0x10 --any-msg --force --dry-run
export def aux-window-post [
  hwnd: int
  msg: int
  w: int = 0
  l: int = 0
  --any-msg  # allow a message outside 0/0x111/0x100/0x101
  --force    # allow a message that can destroy window state (with --any-msg)
  --yes      # consent to message the real desktop for this call
  --dry-run  # resolve the target and return the plan without posting
] {
  let psargs = ['-Action' 'Post' '-Hwnd' $hwnd '-Msg' $msg '-W' $w '-L' $l]
  let psargs = (if $any_msg { $psargs | append '-AnyMsg' } else { $psargs })
  let psargs = (if $force { $psargs | append '-Force' } else { $psargs })
  let psargs = (if $dry_run { $psargs | append '-DryRun' } else { $psargs })
  let psargs = (if $yes { $psargs | append '-Yes' } else { $psargs })
  run-win32 $psargs | from json
}

# Move the cursor and click a mouse button (left, right or middle).
#
# Operates on the real desktop. Coordinates are logical (96-dpi) screen pixels
# and may be negative for a monitor left of or above the primary one.
#
# Returns `{action, target, planned, sent}` where `target` is the window under
# the point, `{hwnd, pid, title, class}`, and `planned` is `{x, y, button}`.
# `--dry-run` resolves that window and returns `sent: false` without moving the
# cursor. A real click needs `--yes` or `AUX_ALLOW_DESKTOP_INPUT=1`.
#
# # Example
# > aux-mouse-click 640 360 right --dry-run
export def aux-mouse-click [
  x: int
  y: int
  button: string = "left"
  --yes      # consent to click the real desktop for this call
  --dry-run  # resolve the window under the point and return the plan
] {
  let psargs = ['-Action' 'MouseClick' '-X' $x '-Y' $y '-Button' $button]
  let psargs = (if $dry_run { $psargs | append '-DryRun' } else { $psargs })
  let psargs = (if $yes { $psargs | append '-Yes' } else { $psargs })
  run-win32 $psargs | from json
}

# List visible #32770 modal dialogs owned by a process.
#
# # Example
# > aux-dialog-list 1234
# [{hwnd: 67502, title: "Save As"}, ...]
export def aux-dialog-list [process_id: int] {
  run-win32 ['-Action' 'Dialogs' '-ProcessId' $process_id] | from json
}

# Accept the first visible modal dialog of a process (WM_COMMAND id 1).
#
# Returns `{action, target, planned, sent}` where `target` is
# `{pid, hwnd, title}` and `planned` is `{index, button_id, buttons}`.
# `--index` picks one when several visible dialogs belong to the process; the
# refusal lists them. The chosen dialog must expose a button with id 1, or the
# accept raises naming the buttons it found. `--dry-run` resolves all of that
# and returns `sent: false`. A real accept needs `--yes` or
# `AUX_ALLOW_DESKTOP_INPUT=1`.
#
# # Example
# > aux-dialog-accept 1234 --dry-run
# > aux-dialog-accept 1234 --index 1 --yes
export def aux-dialog-accept [process_id: int, --index: int, --yes, --dry-run] {
  let psargs = ['-Action' 'AcceptDialog' '-ProcessId' $process_id]
  let psargs = (if $index != null { $psargs | append '-Index' $index } else { $psargs })
  let psargs = (if $dry_run { $psargs | append '-DryRun' } else { $psargs })
  let psargs = (if $yes { $psargs | append '-Yes' } else { $psargs })
  run-win32 $psargs | from json
}
