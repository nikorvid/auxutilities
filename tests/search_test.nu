#!/usr/bin/env nu

use _assert.nu *
use ../utilities/search.nu *

# --- fixtures ---

let dir = ($env.TEMP | path join 'aux-search-test')
if ($dir | path exists) { rm -rf $dir }
mkdir $dir

let txt = ($dir | path join 'sample.txt')
(['alpha' '  indented match' 'beta' 'ALPHA upper'] | str join (char nl)) | save --raw --force $txt
let md = ($dir | path join 'notes.md')
(['alpha in markdown'] | str join (char nl)) | save --raw --force $md

# --- grep ---

let exact = (aux-grep 'alpha' $dir --ext [txt])
assert-equal ($exact | length) 1 "only the lowercase line matches"
assert-equal ($exact.0.line) 1 "line number is 1-based"
assert-equal ($exact.0.text) 'alpha' "matched text"
assert-true (($exact.0.file) | str ends-with 'sample.txt') "file is reported"

let loose = (aux-grep 'alpha' $dir --ext [txt] --ignore-case)
assert-equal ($loose | length) 2 "--ignore-case widens the match"

assert-equal (aux-grep-count 'alpha' $dir) 2 "count without an extension filter"
assert-equal (aux-grep-count 'beta' $dir --ext [txt]) 1 "count with an extension filter"

# --- roots, extensions, encodings ---

let bracket = ($dir | path join '[x]')
mkdir $bracket
'alpha in brackets' | save --raw --force ($bracket | path join 'bracket.txt')

assert-equal (aux-grep-count 'alpha' ($dir + '/')) 3 "a trailing separator does not change the walk"
assert-equal (aux-grep-count 'alpha' ($dir + '\')) 3 "a trailing backslash does not change the walk"
assert-equal (aux-grep-count 'alpha in brackets' $bracket) 1 "a root with glob metacharacters is searched literally"

let paren = ($dir | path join '(x86)')
mkdir $paren
'alpha in parens' | save --raw --force ($paren | path join 'paren.txt')
assert-equal (aux-grep-count 'alpha in parens' $paren) 1 "parentheses in a root are literal"

let upper = ($dir | path join 'UPPER.D')
'alpha upper file' | save --raw --force $upper
assert-equal (aux-grep-count 'alpha upper file' $dir --ext [d]) 1 "--ext is case-insensitive"

let bom = ($dir | path join 'bom.txt')
(bytes build 0xEF 0xBB 0xBF) | save --raw --force $bom
'alpha bom' | save --raw --append $bom
let bom_hit = (aux-grep '^alpha bom$' $bom)
assert-equal ($bom_hit | length) 1 "a UTF-8 BOM does not stop ^ anchors"
assert-equal $bom_hit.0.text 'alpha bom' "the BOM is not part of the matched text"

let u16 = ($dir | path join 'utf16.txt')
let u16_body = ('alpha utf16' | split chars
  | each { |c| [(($c | encode utf-8 | bytes at 0..0) | into int) 0] } | flatten)
(bytes build 0xFF 0xFE ...$u16_body) | save --raw --force $u16
assert-equal (aux-grep-count '^alpha utf16$' $u16) 1 "UTF-16LE with a BOM is decoded"

let cr = ($dir | path join 'cr.txt')
('alpha cr' + (char cr) + 'second cr' + (char cr)) | save --raw --force $cr
assert-equal (aux-grep 'second cr' $cr | get 0.line) 2 "a lone CR starts a new line"
assert-equal (aux-file-excerpt $cr --line 2 --context 0 | get 0.text) 'second cr' "excerpt numbers lone-CR lines"

# A legacy-encoded source file must not vanish. One stray 0xE9 makes the file
# invalid UTF-8; it is decoded as CP1252 and searched, and the fallback is
# announced on stderr so an empty result can never be mistaken for a real miss.
let cp = ($dir | path join 'cp1252.txt')
(bytes build 0x63 0x61 0x66 0xE9 0x20 0x6E 0x6F 0x74 0x65) | save --raw --force $cp
let cp_hit = (aux-grep 'café' $cp)
assert-equal ($cp_hit | length) 1 "a CP1252 file is decoded, not dropped"
assert-equal $cp_hit.0.text 'café note' "the decoded byte reaches the match"
assert-equal (aux-grep-count 'caf' $cp) 1 "grep-count sees the legacy file too"

# The excerpt must make the same call as grep: a file grep searches cannot be
# "not a text file" to the excerpt, or an edit anchor is impossible to get.
let cp_ex = (aux-file-excerpt $cp --line 1 --context 0)
assert-equal ($cp_ex | length) 1 "an excerpt reads the CP1252 file grep reads"
assert-equal $cp_ex.0.text 'café note' "the excerpt returns the decoded byte"

# Genuine binary stays skipped: a NUL, or a control byte no text file carries.
let bin_nul = ($dir | path join 'bin-nul.bin')
(bytes build 0xFF 0xD8 0xFF 0xE0 0x10 0x00) | save --raw --force $bin_nul
assert-equal (aux-grep-count 'caf' $bin_nul) 0 "binary with a NUL is skipped"
assert-raises { aux-file-excerpt $bin_nul --line 1 } --match 'not a text file' "excerpt refuses a NUL-bearing binary too"
let bin_ctl = ($dir | path join 'bin-ctl.bin')
(bytes build 0x01 0x02 0xFF 0xD8 0x63 0x61 0x66) | save --raw --force $bin_ctl
assert-equal (aux-grep-count 'caf' $bin_ctl) 0 "invalid UTF-8 with control bytes is still skipped"
assert-raises { aux-file-excerpt $bin_ctl --line 1 } --match 'not a text file' "excerpt refuses control bytes that are not text"

# A directory is not a file to excerpt: name it, do not leak the I/O error.
let subdir = ($dir | path join 'not-a-file')
mkdir $subdir
assert-raises { aux-file-excerpt $subdir --line 1 } --match 'not a file'
rm -rf $subdir

let big = ($dir | path join 'big.txt')
((1..1200 | each { 'x' } | str join) + ' alpha big') | save --raw --force $big
assert-equal (aux-grep-count 'alpha big' $big --max-kb 1) 0 "--max-kb excludes a larger file"
assert-equal (aux-grep-count 'alpha big' $big --max-kb 0) 1 "--max-kb 0 removes the size cap"

let bin = ($dir | path join 'binary.bin')
(bytes build 0xFF 0xD8 0xFF 0xE0 0x00) | save --raw --force $bin
assert-equal (aux-grep-count 'alpha' $bin) 0 "binary content is skipped"
assert-raises { aux-file-excerpt $bin --line 1 } --match 'not a text file' "excerpt refuses binary files"

assert-raises { aux-grep '(' $dir } --match 'invalid regex' "a bad regex names itself"
assert-raises { aux-file-excerpt $txt --line 1 --context -1 } --match 'must be >= 0' "negative context is rejected"

# --- excerpts keep raw text ---

let block = (aux-file-excerpt $txt --line 2 --context 1)
assert-equal ($block | length) 3 "context widens both ways"
assert-equal ($block.1.line) 2 "anchor line"
assert-equal ($block.1.text) '  indented match' "text is untrimmed"

let anchored = (aux-file-excerpt $txt --pattern 'bet' --context 0)
assert-equal ($anchored | length) 1 "zero context is one line"
assert-equal ($anchored.0.line) 3 "pattern anchor resolves to its line"

# --- excerpts stream instead of loading the file ---

let long = ($dir | path join 'long.txt')
((1..20000 | each { |i| $"line ($i)" }) | str join (char nl)) | save --raw --force $long
let mid = (aux-file-excerpt $long --line 15000 --context 1)
assert-equal ($mid | length) 3 "context widens both ways deep in a long file"
assert-equal $mid.1.line 15000 "line numbers survive a long skip"
assert-equal $mid.1.text 'line 15000' "text of a deep window"
assert-equal (aux-file-excerpt $long --line 1 --context 0 | get 0.text) 'line 1' "the first line is still line 1"

let deep = (aux-file-excerpt $long --pattern '^line 19999$' --context 0)
assert-equal $deep.0.line 19999 "a pattern anchors deep in a long file"

let crlf = ($dir | path join 'crlf.txt')
(['one' 'two' 'three'] | str join ((char cr) + (char nl))) | save --raw --force $crlf
assert-equal (aux-file-excerpt $crlf --line 2 --context 0) [{line: 2, text: 'two'}] "a CRLF line keeps no CR"
assert-equal (aux-file-excerpt $crlf --pattern '^three$' --context 0 | get 0.line) 3 "CRLF patterns anchor"

let bom_ex = (aux-file-excerpt $bom --line 1 --context 0)
assert-equal $bom_ex.0.text 'alpha bom' "an excerpt strips a UTF-8 BOM"
assert-equal (aux-file-excerpt $bom --pattern '^alpha' --context 0 | get 0.line) 1 "a BOM does not stop an anchored pattern"

assert-raises { aux-file-excerpt $big --line 1 --max-kb 1 } --match 'over --max-kb' "--max-kb refuses a file above the cap"
assert-equal (aux-file-excerpt $big --line 1 --max-kb 0 | length) 1 "--max-kb 0 lifts the cap"

# --- failures ---

assert-equal (try { aux-grep 'x' ($dir | path join 'nope') ; 'no-error' } catch { 'raised' }) 'raised' "missing path raises"
assert-equal (try { aux-file-excerpt $txt --line 99; 'no-error' } catch { 'raised' }) 'raised' "out-of-range line raises"
assert-equal (try { aux-file-excerpt $txt; 'no-error' } catch { 'raised' }) 'raised' "no anchor raises"

# An empty file is text with no line 1, not a crash: classify-text has no BOM
# field for it.
let empty = ($dir | path join 'empty.txt')
'' | save --raw --force $empty
assert-equal (try { aux-file-excerpt $empty --line 1; 'no-error' } catch { 'raised' }) 'raised' "an empty file raises the range error, not a missing column"

rm -rf $dir
