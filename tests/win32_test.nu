#!/usr/bin/env nu

use _assert.nu *
use ../utilities/win32.nu *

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
