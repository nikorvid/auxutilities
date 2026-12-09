#!/usr/bin/env nu

use _assert.nu *
use ../utilities/process.nu *

# --- tree ---

let target = ($nu.pid)
let tree = (aux-process-tree $target)
assert-true (($tree | describe) =~ '^(list|table)') "tree is a collection"
assert-true (not ($target in $tree)) "tree excludes the root pid"

let kids = (aux-process-children $target)
assert-true (($kids | describe) =~ '^(list|table)') "children is a collection"

assert-equal ((aux-webview-children $target | describe)) 'int' "webview count is an int"

# --- find ---

let found = (aux-process-find nu)
assert-true (($found | length) >= 1) "finds a nu process"
assert-true ($nu.pid in ($found | get pid)) "finds this process"
for key in [pid ppid name cmdline started] {
    assert-true ($key in ($found.0 | columns)) $"records have ($key)"
}

# Counts of a live process table change between calls, so compare this
# process's own row (a stable pid) instead of the two result sizes.
let self_name = ($found | where pid == $nu.pid | get 0.name)
let upper = (aux-process-find ($self_name | str uppercase))
assert-true ($nu.pid in ($upper | get pid)) "name match is case-insensitive"

let by_cmdline = (aux-process-find --cmdline 'process_test')
assert-true (($by_cmdline | length) >= 1) "cmdline search finds this test"
assert-true (($by_cmdline | all { |p| ($p.cmdline | default '') =~ 'process_test' })) "cmdline filter applied"

assert-raises { aux-process-find '[' } --match 'invalid regex'

# --- stop guards (nothing here is ever killed) ---

assert-raises { aux-process-stop-name '' } --match 'must not be empty'
assert-raises { aux-process-stop-name '   ' } --match 'must not be empty'
assert-raises { aux-process-stop-name '.*' } --match 'matches every process'

# A blocklist of spellings must not be the only guard: these all match every
# process without being spelled `.*`.
for pattern in ['.+' '.*$' '^.*' '\w+' '^.+$'] {
    assert-raises { aux-process-stop-name $pattern } --match 'matches every process' $"($pattern) is refused"
}

let none = (aux-process-stop-name 'zzz-no-such-process-zzz')
assert-equal ($none | get matched) 0 "unknown name matches nothing"
assert-equal ($none | get stopped) [] "nothing stopped"

let plan = (aux-process-stop-name 'zzz-no-such-process-zzz' --dry-run)
assert-equal ($plan | get matched) 0 "dry run reports no matches"
assert-equal ($plan | get would_stop) [] "dry run lists nothing"

# --- self and ancestor exclusion ---

let selfplan = (aux-process-stop-name nu --dry-run)
assert-true (($selfplan | get matched) >= 1) "dry run matches this nu"
assert-true ($nu.pid in ($selfplan | get blocked | get pid)) "this process is blocked"
assert-true (not ($nu.pid in ($selfplan | get would_stop | get pid))) "this process is never a target"

let protplan = (aux-process-stop-name svchost --dry-run)
assert-equal ($protplan | get would_stop) [] "OS-critical names are never targets"
assert-equal ($protplan | get matched) (($protplan | get blocked) | length) "every svchost-family match is blocked, not only the exact name"

assert-raises { aux-process-stop-tree 4 } --match 'refusing'
assert-raises { aux-process-stop-tree $nu.pid } --match 'ancestor|this process'

# 999999 is odd, and Windows pids are always multiples of 4, so this cannot
# name a live process: the failure path is safe to exercise.
let ghost = (aux-process-stop-tree 999999 --dry-run)
assert-equal ($ghost | get stopped) false "dry run of an unknown pid stops nothing"
assert-equal ($ghost | get tree) [] "unknown pid has no tree"
assert-raises { aux-process-stop-tree 999999 } --match '999999'

# --- webview children: direct child counted, name match case-insensitive ---

# A copy of cmd.exe named MSEDGEWEBVIEW2.EXE is a *direct* child of this
# process, which the old `ppid in descendants` filter skipped, and the
# upper-case name proves the match ignores case. No real WebView2 is needed.
let wv_dir = ($env.TEMP | path join $"demo-webview-($nu.pid)-(random int)")
mkdir $wv_dir
let fake = ($wv_dir | path join 'MSEDGEWEBVIEW2.EXE')
cp (($env.SystemRoot | path join 'System32' 'cmd.exe')) $fake

let wv_failure = (try {
        assert-true (($fake | path exists) and (((ls $fake | get 0.size) | into int) > 0)) "fake webview executable is readable"

        let fake_job = (job spawn --auto-kill { ^$fake '/c' 'ping -n 10 127.0.0.1 >nul' | ignore })
        mut kids: list<int> = []
        for _ in 0..50 {
            $kids = (ps | where ppid == $nu.pid | where name =~ '(?i)msedgewebview2' | get pid)
            if not ($kids | is-empty) { break }
            sleep 50ms
        }
        assert-true (not ($kids | is-empty)) "fake webview child is running"
        assert-true ((aux-webview-children $nu.pid) >= 1) "a direct child counts, and the name match is case-insensitive"

        for p in $kids { try { aux-process-stop-tree $p | ignore } catch { } }
        try { job kill $fake_job } catch { }
        null
    } catch { |err|
        ($err.msg? | default "assertion failed")
    })

for p in (do -i { ps | where ppid == $nu.pid | where name =~ '(?i)msedgewebview2' | get pid } | default []) {
    try { aux-process-stop-tree $p | ignore } catch { }
}
rm -rf $wv_dir
assert-equal ($wv_dir | path exists) false "webview fixture is cleaned up"
if not ($wv_failure | is-empty) {
    error make { msg: $wv_failure }
}

