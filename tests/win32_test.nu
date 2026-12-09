#!/usr/bin/env nu

use _assert.nu *
use ../utilities/win32.nu *
use ../utilities/internal.nu [ps-exe]

# Desktop-driving assertions are opt-in: a test suite must not click, focus or
# message the user's real windows. Set AUX_UI_TESTS=1 to include them.
let ui = (($env.AUX_UI_TESTS? | default '') != '')

assert-equal ((aux-dialog-list 0 | describe)) 'list<any>' "dialog list for pid 0 is empty"

let windows = (aux-window-list)
assert-true (($windows | describe) =~ '^(list|table)') "window list is a collection"

if not ($windows | is-empty) {
    let first = ($windows | first)
    for key in [hwnd pid title class visible] {
        assert-true ($key in ($first | columns)) $"window records have ($key)"
    }

    let pid = ($first.pid)
    let same = (aux-window-list $pid)
    assert-true (($same | all { |w| $w.pid == $pid })) "pid filter keeps only that pid"
    assert-true (($same | length) <= ($windows | length)) "pid filter never widens"

    let everything = (aux-window-list --all)
    assert-true (($everything | length) >= ($windows | length)) "--all is a superset"
}

# --- failure paths (no side effects) ---

assert-raises { aux-window-post 1 0 } --match 'no such window'
assert-raises { aux-window-focus 1 } --match 'no such window'
assert-raises { aux-window-focus 0 } --match 'invalid hwnd'
assert-raises { aux-mouse-click 1 1 banana } --match 'unknown button'
assert-raises { aux-menu-click 1 'File>Open' } --match 'no such window'
assert-raises { aux-dialog-accept 999999 } --match 'no dialog found'

# --- dry runs validate the target and send nothing ---

assert-raises { aux-window-post 1 0 --dry-run } --match 'no such window'
assert-raises { aux-menu-click 1 'File>Open' --dry-run } --match 'no such window'
assert-raises { aux-dialog-accept 999999 --dry-run } --match 'no dialog found'
assert-raises { aux-mouse-click 1 1 banana --dry-run } --match 'unknown button'

if not ($windows | is-empty) {
    let hwnd = ($windows | first | get hwnd)

    let plan = (aux-window-post $hwnd 0 --dry-run)
    for key in [action target planned sent] {
        assert-true ($key in ($plan | columns)) $"plan has ($key)"
    }
    for key in [hwnd pid title class] {
        assert-true ($key in ($plan.target | columns)) $"plan target has ($key)"
    }
    assert-equal $plan.action 'window-post' "post plan action"
    assert-equal $plan.sent false "post dry run must not send"
    assert-equal $plan.target.hwnd $hwnd "post plan resolves the hwnd"
    assert-equal $plan.planned.msg 0 "post plan message id"

    let click = (aux-mouse-click 1 1 --dry-run)
    assert-equal $click.action 'mouse-click' "click plan action"
    assert-equal $click.sent false "click dry run must not send"
    assert-equal $click.planned.x 1 "click plan x"
    assert-equal $click.planned.button 'left' "click plan button"
    assert-true (($click.target | columns) | is-not-empty) "click plan resolves a target"
}

# --- window-post message policy (dry runs only) ---

if not ($windows | is-empty) {
    let hwnd = ($windows | first | get hwnd)

    # The default allowlist passes policy and still never sends when dry.
    for id in [0 0x111 0x100 0x101] {
        let plan = (aux-window-post $hwnd $id --dry-run)
        assert-equal $plan.sent false $"msg ($id) dry run must not send"
        assert-equal $plan.planned.policy 'default' $"msg ($id) is allowlisted"
    }

    # A state-destroying id refuses and names the message and the window.
    assert-raises { aux-window-post $hwnd 0x10 --dry-run } --match 'refusing 0x10 \(WM_CLOSE\) .*\(pid \d+\)'
    assert-raises { aux-window-post $hwnd 0x112 --dry-run } --match 'refusing 0x112 \(WM_SYSCOMMAND\)'
    # --force alone is not enough: both flags are required, and still no send.
    assert-raises { aux-window-post $hwnd 0x10 --force --dry-run } --match 'WM_CLOSE'
    let forced = (aux-window-post $hwnd 0x10 --any-msg --force --dry-run)
    assert-equal $forced.sent false "forced close dry run must not send"
    assert-equal $forced.planned.policy 'force' "forced close reports its policy"

    # A neutral id outside the allowlist needs --any-msg and nothing more.
    assert-raises { aux-window-post $hwnd 0x200 --dry-run } --match 'refusing 0x200 \(unknown\)'
    let custom = (aux-window-post $hwnd 0x200 --any-msg --dry-run)
    assert-equal $custom.sent false "custom msg dry run must not send"
    assert-equal $custom.planned.policy 'any-msg' "custom msg reports its policy"

    # Message ids are uint32. 0x80000000 used to fail an [int] cast inside the
    # policy lookup; it must resolve like any other unknown id.
    let high = (aux-window-post $hwnd 0x80000000 --any-msg --dry-run)
    assert-equal $high.sent false "high msg dry run must not send"
    assert-equal $high.planned.msg 2147483648 "high msg id survives as uint32"
    assert-equal $high.planned.name 'unknown' "high msg is outside the named set"
    assert-equal $high.planned.policy 'any-msg' "high msg needs --any-msg"

    let max = (aux-window-post $hwnd 0xFFFFFFFF --any-msg --dry-run)
    assert-equal $max.planned.msg 4294967295 "0xFFFFFFFF is preserved"

    assert-raises { aux-window-post $hwnd 0x80000000 --dry-run } --match 'refusing 0x80000000 \(unknown\)'
}

# --- dialog index (needs no live dialog) ---

assert-raises { aux-dialog-accept 999999 --index 3 } --match 'index 3 is out of range'
assert-raises { aux-dialog-accept 999999 --index 0 } --match 'index 0 is out of range'
assert-raises { aux-dialog-accept 999999 } --match 'no dialog found'

# --- desktop gate: a real run refuses without --yes or the env opt-in ---

if not ($windows | is-empty) {
    let hwnd = ($windows | first | get hwnd)

    with-env { AUX_ALLOW_DESKTOP_INPUT: '' } {
        # The refusal must name the action and the resolved target.
        assert-raises { aux-window-post $hwnd 0 } --match 'aux-window-post: refusing to post 0x0 to .*\(pid \d+\)'
        assert-raises { aux-menu-click $hwnd 'File>Open' } --match "aux-menu-click: refusing to click menu item 'File>Open' on .*\\(pid \\d+\\)"
        assert-raises { aux-mouse-click 1 1 } --match 'aux-mouse-click: refusing to click \(1,1\) left on .*\(pid \d+\)'
        # Dialog validation precedes the gate, so a process without a dialog
        # still reports "no dialog found" (the gate needs a real modal to reach).
        assert-raises { aux-dialog-accept 999999 } --match 'no dialog found'

        # The env opt-in counts only when exactly "1".
        with-env { AUX_ALLOW_DESKTOP_INPUT: 'true' } {
            assert-raises { aux-window-post $hwnd 0 } --match 'aux-window-post: refusing'
        }

        # --dry-run never needs the gate.
        assert-equal ((aux-window-post $hwnd 0 --dry-run).sent) false "dry run ignores the gate"
    }
}

# --- explicit -Path wins over a stale AUX_PATH ---

# AUX_PATH is how a non-ASCII path reaches the backend, and there is no way to
# clear it from Nushell. An explicitly passed -Path must still win, or an
# ambient variable silently redirects the screenshot. Pointing -Path at a
# directory makes the precedence observable without writing an image: the
# "is a directory" error can only be raised after that value won.
const win32_ps1 = (path self | path dirname | path join '..' 'scripts' 'win32.ps1')
let ps_exe = (ps-exe)
let scratch = ($env.TEMP | path join 'auxutilities-win32-env-test')
if not ($scratch | path exists) { mkdir $scratch }
let ambient = ($scratch | path join 'ambient.png')
rm -f $ambient

let result = (with-env { AUX_PATH: $ambient } {
    ^$ps_exe -NoProfile -ExecutionPolicy Bypass -File $win32_ps1 -Action Screenshot -Hwnd 1 -Path $scratch | complete
})
assert-equal $result.exit_code 1 "screenshot with a directory path fails"
assert-true ($result.stderr =~ 'output path is a directory') "explicit -Path wins over AUX_PATH"
assert-true (not ($ambient | path exists)) "ambient AUX_PATH was not used"
rm -rf $scratch

# --- a backend failure is exactly one stderr line ---

# The top-level catch must reduce a thrown error to its first line. Without it
# PowerShell's "At line: ..." call-site block arrives and the caller's
# `lines | first` reports a fragment of the bracket instead of the reason.
let bad = (^$ps_exe -NoProfile -ExecutionPolicy Bypass -File $win32_ps1 -Action Post -Hwnd 999999 -Msg 0 | complete)
assert-equal $bad.exit_code 1 "backend failure exits 1"
assert-equal (($bad.stderr | str trim | lines) | length) 1 "stderr is one line"
assert-true (not ($bad.stderr =~ 'At line:')) "no PowerShell call-site bracket"
assert-true ($bad.stderr =~ 'no such window: 999999') "the real reason is preserved"

# --- opt-in desktop tests ---

if $ui and not ($windows | is-empty) {
    # The gate for real actions: either --yes or this variable, for the block.
    with-env { AUX_ALLOW_DESKTOP_INPUT: '1' } {
        let hwnd = ($windows | first | get hwnd)

        # WM_NULL is a no-op message; it proves delivery without changing anything.
        let post = (aux-window-post $hwnd 0)
        assert-equal $post.action 'window-post' "post action"
        assert-equal $post.sent true "post WM_NULL to a live window"

        let shot = ($env.TEMP | path join 'auxutilities-win32-test.png')
        assert-equal (aux-window-screenshot $hwnd $shot) "OK" "screenshot a live window"
        assert-true (((ls $shot | get 0.size) | into int) > 0) "screenshot is not empty"
        rm -f $shot
    }
}
