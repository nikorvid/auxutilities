#!/usr/bin/env nu

use _assert.nu *
use ../utilities/shot.nu *
use ../utilities/internal.nu [parse-magick-ae]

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

# Dry run: absolute paths, reports a write, touches nothing.
let dry = (aux-shot-accept $baseline $candidate --dry-run)
assert-equal $dry.baseline ($baseline | path expand) "dry run baseline is absolute"
assert-equal $dry.candidate ($candidate | path expand) "dry run candidate is absolute"
assert-equal $dry.would_write true "different images would write"
assert-equal (open --raw $baseline) (open --raw ($fixtures | path join 'odd.png')) "dry run left the baseline untouched"

let accepted = (aux-shot-accept $baseline $candidate)
assert-equal $accepted.baseline ($baseline | path expand) "accept returns an absolute baseline path"
assert-equal $accepted.candidate ($candidate | path expand) "accept returns an absolute candidate path"
assert-equal $accepted.bytes ((ls $candidate | get 0.size) | into int) "byte count reported"
assert-equal (open --raw $baseline) (open --raw $candidate) "baseline replaced"

# Now identical, so a dry run says no write.
let settled = (aux-shot-accept $baseline $candidate --dry-run)
assert-equal $settled.would_write false "identical baseline needs no write"

assert-raises { aux-shot-accept $baseline $baseline } --match 'same file'
assert-raises { aux-shot-accept $baseline ($dir | path join 'nope.png') } --match 'not found'
assert-raises { aux-shot-accept ($dir + '\') $candidate } --match 'must name a file'

# A directory is not an image: name it rather than letting magick/nushell fail
# with an I/O error that does not say which argument was wrong.
assert-raises { aux-shot-diff $dir $candidate } --match 'not a file'
assert-raises { aux-shot-accept ($dir | path join 'made.png') $dir } --match 'candidate is not a file'

# --- parent handling: no silent recursive mkdir ---

let missing_parent = ($dir | path join 'absent' 'baseline.png')
assert-raises { aux-shot-accept $missing_parent $candidate } --match 'destination directory does not exist'
assert-equal (($missing_parent | path dirname) | path exists) false "refused accept created nothing"

# --mkdir creates exactly one level (its parent, $dir, exists).
let one = ($dir | path join 'made' 'baseline.png')
let made = (aux-shot-accept $one $candidate --mkdir)
assert-equal ($made.baseline | path expand) ($one | path expand) "mkdir accept returns an absolute path"
assert-true (($one | path dirname) | path exists) "--mkdir created one level"
assert-equal (open --raw $one) (open --raw $candidate) "--mkdir wrote the baseline"

# --mkdir must not create a tree.
let deep = ($dir | path join 'deep' 'a' 'baseline.png')
assert-raises { aux-shot-accept $deep $candidate --mkdir } --match 'one level only'
assert-equal (($deep | path dirname) | path exists) false "recursive --mkdir created nothing"

# A dry run with --mkdir reports the plan without creating the directory.
let planned = ($dir | path join 'planned' 'baseline.png')
let plan = (aux-shot-accept $planned $candidate --mkdir --dry-run)
assert-equal $plan.would_write true "dry run with --mkdir reports a write"
assert-equal (($planned | path dirname) | path exists) false "dry run did not create the directory"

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
#
# The metric parser is tested directly, because ImageMagick is absent on this
# machine and present on CI: the branch that broke there must not be reachable
# only there.
assert-equal (parse-magick-ae '0 (0)') 0 "IM7 identical: first token is the count"
assert-equal (parse-magick-ae '12 (0.0833)') 12 "IM7 differing: parentheses are the normalised error"
assert-equal (parse-magick-ae '0') 0 "IM6 prints only the count"
assert-equal (parse-magick-ae "  34\n") 34 "surrounding whitespace is ignored"
assert-equal (parse-magick-ae '') null "no output yields no count"
assert-equal (parse-magick-ae 'unable to read image') null "a diagnostic is not a count"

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
