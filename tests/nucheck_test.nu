#!/usr/bin/env nu

use _assert.nu *
use ../utilities/nucheck.nu *

# Everything is written under $env.TEMP and removed at the end, so the test
# never leaves a file behind and never checks a path it does not own.
let dir = ($env.TEMP | path join 'auxutilities-nucheck-test')
if ($dir | path exists) { rm -r $dir }
mkdir $dir

# --- a real module parses clean ---

let module = ($env.FILE_PWD | path dirname | path join 'utilities/search.nu')
let clean = (aux-nu-check [$module])
assert-equal $clean [] "a clean module yields no diagnostics"
assert-true (($clean | describe) | str starts-with 'list') "a clean result is still a list"
assert-equal (aux-nu-check [$module] --fail) [] "--fail does not raise on a clean module"

# --- a deliberate syntax error ---

let syntax = ($dir | path join 'syntax.nu')
"export def aux-test [] {\n  let x = (\n}\n" | save --force $syntax
let syntax_rows = (aux-nu-check [$syntax])
assert-true (($syntax_rows | length) >= 1) "a syntax error is reported"
let syntax_first = ($syntax_rows | first)
assert-equal $syntax_first.severity 'Error' "syntax severity is Error"
assert-true (not (($syntax_first.message | str trim) == '')) "syntax message is non-empty"
assert-equal $syntax_first.file $syntax "the record names the file"
assert-true ($syntax_first.start | describe | str starts-with 'int') "start offset is an int"

# `--limit` is passed straight to --ide-check, which stops at that count.
assert-equal ((aux-nu-check [$syntax] --limit 1) | length) 1 "--limit caps diagnostics"

# --- a deliberate unknown command ---

let unknown = ($dir | path join 'unknown.nu')
"const value = (no-such-command-xyz)\n" | save --force $unknown
let unknown_rows = (aux-nu-check [$unknown])
assert-true (($unknown_rows | length) >= 1) "an unresolvable command is reported"
assert-equal ($unknown_rows | first | get severity) 'Error' "unknown command severity is Error"
assert-true (not ((($unknown_rows | first | get message) | str trim) == '')) "unknown command message is non-empty"

# --- --fail raises, with a one-line summary ---

assert-raises { aux-nu-check [$syntax] --fail } --match 'aux-nu-check: [0-9]+ error'
assert-raises { aux-nu-check [$syntax $unknown] --fail } --match 'in 2 files'
assert-raises { aux-nu-check [$syntax] --fail } --match 'first: .*syntax\.nu'

# --- a missing file raises naming the path ---

let missing = ($dir | path join 'does-not-exist.nu')
assert-raises { aux-nu-check [$missing] } --match 'no such file'
assert-raises { aux-nu-check [$missing] } --match 'does-not-exist\.nu'

# A directory is not a file to parse.
assert-raises { aux-nu-check [$dir] } --match 'not a file'

# --- a non-.nu file is accepted, not refused ---

let text = ($dir | path join 'plain.txt')
"let x = 1\n" | save --force $text
assert-equal (aux-nu-check [$text]) [] "a non-.nu file is parsed as Nushell source"

# --- several clean files at once ---

assert-equal (aux-nu-check [$module $text]) [] "several clean files yield one empty list"

rm -r $dir
