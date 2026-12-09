#!/usr/bin/env nu

use _assert.nu *
use ../utilities/asset.nu *

let fixtures = ($env.FILE_PWD | path join 'fixtures')
let root = ($env.TEMP | path join 'auxutilities-asset-test')
if ($root | path exists) {
    rm -r $root
}
mkdir $root

# 4x4 PNG: clean.
cp ($fixtures | path join 'pot.png') ($root | path join 'hero.png')
# 3x2 PNG: power-of-two violation.
cp ($fixtures | path join 'odd.png') ($root | path join 'odd.png')
# Good dimensions, bad name.
cp ($fixtures | path join 'pot.png') ($root | path join 'Big Image.png')
# Disallowed extension.
"not really a bitmap" | save --raw --force ($root | path join 'sprite.psd')
# Documentation: skipped entirely.
"readme" | save --raw --force ($root | path join 'notes.txt')
# Broken PNGs: one bad file must not abort the whole run.
cp ($fixtures | path join 'empty.png') ($root | path join 'empty.png')
cp ($fixtures | path join 'notpng.png') ($root | path join 'notpng.png')
# A header-only PNG with valid dimensions but no IDAT/IEND is still truncated.
cp ($fixtures | path join 'ihdronly.png') ($root | path join 'ihdronly.png')

let issues = (aux-asset-lint $root)
assert-equal ($issues | where rule == 'power-of-two' | length) 1 "one power-of-two issue"
assert-equal ($issues | where rule == 'naming' | length) 1 "one naming issue"
assert-equal ($issues | where rule == 'extension' | length) 1 "one extension issue"
assert-equal ($issues | where file =~ 'hero\.png' | length) 0 "clean file not reported"
assert-equal ($issues | where file =~ 'empty\.png' and rule == 'png' | length) 1 "empty png is reported"
assert-equal ($issues | where file =~ 'notpng\.png' and rule == 'png' | length) 1 "text-content png is reported"
assert-equal ($issues | where file =~ 'ihdronly\.png' and rule == 'png' | length) 1 "header-only png is reported"

# Hidden directories (engine caches such as .godot/) are not descended into,
# but a hidden file directly in the root is still linted.
mkdir ($root | path join '.cache')
cp ($fixtures | path join 'pot.png') ($root | path join '.cache' 'Bad Name.png')
assert-equal ((aux-asset-lint $root) | where file =~ '\.cache' | length) 0 "hidden directory is skipped"
cp ($fixtures | path join 'pot.png') ($root | path join '.hidden.png')
assert-equal ((aux-asset-lint $root) | where file =~ '\.hidden\.png' and rule == 'naming' | length) 1 "hidden file is still linted"

# A directory named with glob metacharacters must still be scanned.
let bracket = ($env.TEMP | path join 'auxutilities-asset-[bracket]')
if ($bracket | path exists) {
    rm -r $bracket
}
mkdir $bracket
cp ($fixtures | path join 'pot.png') ($bracket | path join 'Bad Name.png')
assert-equal ((aux-asset-lint $bracket) | where rule == 'naming' | length) 1 "glob metachar root works"

# Size budget is a flag so a stray number cannot be read as the directory.
let big = ($env.TEMP | path join 'auxutilities-asset-budget')
if ($big | path exists) {
    rm -r $big
}
mkdir $big
"0123456789" | save --raw --force ($big | path join 'chunk.ogg')
assert-equal ((aux-asset-lint $big --max-kb 0) | where rule == 'size' | length) 1 "size budget enforced"

assert-raises { aux-asset-lint ($env.TEMP | path join 'auxutilities-does-not-exist') } --match 'no such directory'

# A file the OS refuses to hand over must surface as an `unreadable` finding,
# not a silent "clean" and not an aborted walk. Windows needs an explicit deny
# ACE; a host without icacls skips this block.
let denied_dir = ($env.TEMP | path join 'auxutilities-asset-denied')
do -i { rm -rf $denied_dir }
mkdir $denied_dir
let denied = ($denied_dir | path join 'denied.png')
cp ($fixtures | path join 'pot.png') $denied
let has_icacls = (not ((which icacls | where { |r| not ($r.path | is-empty) }) | is-empty))
if $has_icacls {
    ^icacls $denied /deny ($env.USERNAME + ':(R)') | ignore
    let rows = (aux-asset-lint $denied_dir)
    assert-equal (($rows | where rule == 'unreadable' and file =~ 'denied\.png') | length) 1 "an unreadable file is a finding"
    assert-true ((($rows | where rule == 'unreadable') | get 0.detail) =~ 'could not read') "the unreadable detail says what failed"
    ^icacls $denied /remove:d $env.USERNAME | ignore
}

# The test runner has no teardown: an assertion above that fails skips this
# block and leaves the trees behind, which is the price of no `finally`. On a
# green run every directory this file created is gone.
for temp in [$root $bracket $big $denied_dir] {
    if ($temp | path exists) {
        rm -rf $temp
    }
}
assert-equal ((($root | path exists) or ($bracket | path exists) or ($big | path exists) or ($denied_dir | path exists))) false "no temp directory left behind"
