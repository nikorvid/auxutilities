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

# Dry run: absolute path, no write, never needs --force.
let dry = (aux-file-normalize $file 'lf' --dry-run)
assert-equal $dry.path ($file | path expand) "dry run returns an absolute path"
assert-equal $dry.would_change true "dry run predicts a change"
assert-equal (open --raw $file) "a\r\nb\r\n" "dry run writes nothing"

let to_lf = (aux-file-normalize $file 'lf')
assert-equal $to_lf.changed true "reports a change"
assert-equal $to_lf.path ($file | path expand) "normalize returns an absolute path"
assert-equal (open --raw $file) "a\nb\n" "normalize to lf"
assert-equal ($"($file).tmp" | path exists) false "staged temp removed"
assert-equal ($"($file).old" | path exists) false "swap aside removed"

let noop = (aux-file-normalize $file 'lf')
assert-equal $noop.changed false "second pass is a no-op"

# A relative input still reports an absolute path. Measured from the file's own
# directory so the relative path stays on one drive: CI checks out to D: while
# TEMP lives on C:, and `path relative-to` cannot cross roots.
let rel_run = (do {
    cd ($file | path dirname)
    aux-file-normalize ($file | path basename) 'lf'
})
assert-equal $rel_run.path ($file | path expand) "relative input yields an absolute path"

aux-file-normalize $file 'crlf' | ignore
assert-equal (open --raw $file) "a\r\nb\r\n" "normalize to crlf"

# A UTF-8 BOM is load-bearing and must survive the rewrite.
"\u{FEFF}a\r\nb\r\n" | save --raw --force $file
aux-file-normalize $file 'lf' | ignore
assert-equal ((open --raw $file) | encode hex) "EFBBBF610A620A" "BOM preserved across normalize"

# Classic-Mac line endings are normalised too.
"a\rb\rc" | save --raw --force $file
aux-file-normalize $file 'lf' | ignore
assert-equal (open --raw $file) "a\nb\nc" "lone CR normalised"

assert-raises { aux-file-normalize $file 'CRLF' } --match 'unknown ending'

# A path that cannot be normalized says why, instead of surfacing the raw
# File-not-found / I-O error from `open --raw`.
let missing = ($env.TEMP | path join 'auxutilities-text-test-missing.txt')
if ($missing | path exists) { rm -f $missing }
assert-raises { aux-file-normalize $missing 'lf' } --match 'no such file'
assert-raises { aux-file-normalize $missing 'lf' } --match 'auxutilities-text-test-missing\.txt'

let as_dir = ($env.TEMP | path join 'auxutilities-text-test-dir')
if ($as_dir | path exists) { rm -rf $as_dir }
mkdir $as_dir
assert-raises { aux-file-normalize $as_dir 'lf' } --match 'not a file'
assert-raises { aux-file-normalize $as_dir 'lf' --dry-run } --match 'not a file'
rm -rf $as_dir

# --- text lines ---

"a\n\n b \n" | save --raw --force $file
assert-equal (aux-text-lines $file) ["a" "b"] "non-empty trimmed lines"

# A UTF-8 BOM must not survive into the first line.
"\u{FEFF}alpha\nbeta" | save --raw --force $file
assert-equal (aux-text-lines $file) ["alpha" "beta"] "BOM stripped"

# A long file streams: the window is the output, not the whole file.
let long_lines = (1..3000 | each { |i| if ($i mod 3) == 0 { '   ' } else { $"  row ($i)  " } })
$long_lines | str join "\n" | save --raw --force $file
let rows = (aux-text-lines $file)
assert-equal ($rows | length) 2000 "empty lines dropped across a long file"
assert-equal $rows.0 'row 1' "first kept row is trimmed"
assert-equal ($rows | last) 'row 2999' "last kept row is trimmed"

assert-raises { aux-text-lines $file --max-kb 1 } --match 'over --max-kb' "--max-kb refuses a file above the cap"
assert-equal ((aux-text-lines $file --max-kb 0) | length) 2000 "--max-kb 0 lifts the cap"

# --- backup ---

"payload" | save --raw --force $file
if ($backup | path exists) { rm -f $backup }

let dry_backup = (aux-file-backup $file --dry-run)
assert-equal $dry_backup.source ($file | path expand) "dry run source is absolute"
# The backup does not exist yet, so expanding it cannot canonicalise the short
# 8.3 TEMP the runner uses. Build the expectation from the existing file.
assert-equal $dry_backup.backup (($file | path expand) + '.bak') "dry run backup is absolute"
assert-equal $dry_backup.overwrites false "dry run sees no existing backup"
assert-equal $dry_backup.bytes 7 "dry run reports the byte count"
assert-equal ($backup | path exists) false "dry run writes no backup"

let made = (aux-file-backup $file)
assert-equal $made.source ($file | path expand) "backup source is absolute"
assert-equal $made.backup ($backup | path expand) "backup path is absolute"
assert-equal $made.bytes 7 "backup byte count"
assert-equal (open --raw $backup) "payload" "backup content"

# Dry run reports the overwrite and does not need --force even though the
# backup already exists.
let dry_over = (aux-file-backup $file --dry-run)
assert-equal $dry_over.overwrites true "dry run reports the overwrite"
assert-equal (open --raw $backup) "payload" "dry run leaves the backup untouched"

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
