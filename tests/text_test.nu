#!/usr/bin/env nu

use _assert.nu *
use ../utilities/text.nu *

assert-equal (aux-text-squeeze "  a   b \n c  ") "a b c" "squeeze"

let file = ($env.TEMP | path join 'auxutilities-text-test.txt')
let backup = $"($file).bak"
for target in [$file $backup] {
    if ($target | path exists) {
        rm -f $target
    }
}

# --- normalize ---

"a\r\nb\r\n" | save --raw --force $file
let to_lf = (aux-file-normalize $file 'lf')
assert-equal $to_lf.changed true "reports a change"
assert-equal (open --raw $file) "a\nb\n" "normalize to lf"

let noop = (aux-file-normalize $file 'lf')
assert-equal $noop.changed false "second pass is a no-op"

aux-file-normalize $file 'crlf' | ignore
assert-equal (open --raw $file) "a\r\nb\r\n" "normalize to crlf"

# Classic-Mac line endings are normalised too.
"a\rb\rc" | save --raw --force $file
aux-file-normalize $file 'lf' | ignore
assert-equal (open --raw $file) "a\nb\nc" "lone CR normalised"

assert-raises { aux-file-normalize $file 'CRLF' } --match 'unknown ending'

# --- text lines ---

"a\n\n b \n" | save --raw --force $file
assert-equal (aux-text-lines $file) ["a" "b"] "non-empty trimmed lines"

# A UTF-8 BOM must not survive into the first line.
"\u{FEFF}alpha\nbeta" | save --raw --force $file
assert-equal (aux-text-lines $file) ["alpha" "beta"] "BOM stripped"

# --- backup ---

"payload" | save --raw --force $file
let made = (aux-file-backup $file)
assert-equal $made.backup $backup "backup path"
assert-equal $made.bytes 7 "backup byte count"
assert-equal (open --raw $backup) "payload" "backup content"

assert-raises { aux-file-backup $file } --match 'already exists'

"changed" | save --raw --force $file
aux-file-backup $file --force | ignore
assert-equal (open --raw $backup) "changed" "force overwrites the backup"

# A UTF-16 file must be refused, not silently transcoded to UTF-8 (which would
# also drop its BOM).
0x[FF FE 61 00 0D 00 0A 00] | save --raw --force $file
assert-raises { aux-file-normalize $file 'lf' } --match 'UTF-16'
assert-equal ((open --raw $file) | encode hex) "FFFE61000D000A00" "UTF-16 bytes untouched"

# A .bak that is a hard link to another file must be replaced, not written
# through: `cp` follows links, which would clobber the linked file.
let linked = ($env.TEMP | path join 'auxutilities-text-test-linked.txt')
if ($linked | path exists) { rm -f $linked }
"linked-payload" | save --raw --force $linked
if ($backup | path exists) { rm -f $backup }
let made_link = (try {
    (^powershell -NoProfile -Command $"New-Item -ItemType HardLink -Path '($backup)' -Target '($linked)' | Out-Null" | complete).exit_code
  } catch { 1 })
"new-payload" | save --raw --force $file
aux-file-backup $file --force | ignore
if $made_link == 0 {
    assert-equal (open --raw $linked) "linked-payload" "hard-link target untouched"
    assert-equal (open --raw $backup) "new-payload" "backup replaced with a real file"
} else {
    assert-equal (open --raw $backup) "new-payload" "force overwrite without a link"
}
rm -f $linked

for target in [$file $backup] {
    if ($target | path exists) { rm -f $target }
}
