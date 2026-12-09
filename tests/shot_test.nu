#!/usr/bin/env nu

use _assert.nu *
use ../utilities/shot.nu *

let fixtures = ($env.FILE_PWD | path join 'fixtures')
let dir = ($env.TEMP | path join 'auxutilities-shot-test')
if ($dir | path exists) {
    rm -r $dir
}
mkdir $dir

let baseline = ($dir | path join 'baseline.png')
let candidate = ($dir | path join 'candidate.png')
cp ($fixtures | path join 'odd.png') $baseline
cp ($fixtures | path join 'pot.png') $candidate

# --- accept ---

let accepted = (aux-shot-accept $baseline $candidate)
assert-equal $accepted.bytes ((ls $candidate | get 0.size) | into int) "byte count reported"
assert-equal (open --raw $baseline) (open --raw $candidate) "baseline replaced"

assert-raises { aux-shot-accept $baseline $baseline } --match 'same file'
assert-raises { aux-shot-accept $baseline ($dir | path join 'nope.png') } --match 'not found'

# An empty candidate must never zero out the golden image. The filename does
# not contain "empty", so `--match` cannot be satisfied by the path alone.
let zero = ($dir | path join 'zero.png')
cp ($fixtures | path join 'empty.png') $zero
let before = (open --raw $baseline)
assert-raises { aux-shot-accept $baseline $zero } --match 'candidate is empty'
assert-equal (open --raw $baseline) $before "baseline untouched after a refused accept"

# A .png candidate that is not a PNG is refused rather than promoted.
let fake = ($dir | path join 'fake.png')
"not a png" | save --raw --force $fake
assert-raises { aux-shot-accept $baseline $fake } --match 'not a PNG'

# --- diff ---

let has_magick = (not ((which magick | where { |r| not ($r.path | is-empty) }) | is-empty))

if $has_magick {
    let same = (aux-shot-diff $baseline $candidate)
    assert-equal $same.pixels 0 "identical images diff to zero"
    assert-equal $same.changed false "identical images are unchanged"
} else {
    assert-raises { aux-shot-diff $baseline $candidate } --match 'magick not found'
    assert-raises { aux-shot-diff ($dir | path join 'nope.png') $candidate } --match 'not found'
}

rm -r $dir
