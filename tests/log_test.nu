#!/usr/bin/env nu

use _assert.nu *
use ../utilities/log.nu *

let sample = ([
  "Godot Engine v4.3"
  "ERROR: Invalid call. Nonexistent function 'boom'."
  "   at: _ready (player.gd:10)"
  "WARNING: texture too large"
  "INFO: ready"
  "SCRIPT ERROR: Parse Error: unexpected token"
] | str join "\n")

let records = ($sample | aux-log-parse)
assert-equal ($records | length) 4 "four records"
assert-equal $records.0.level "error" "first level lowercased"
assert-equal $records.0.line 2 "first line number"
assert-true (($records.0.message) | str contains "player.gd:10") "at: continuation appended"
assert-equal $records.1.level "warning" "warning level"
assert-equal $records.2.level "info" "info level"
assert-equal $records.3.level "script error" "script error level"
assert-equal $records.3.message "Parse Error: unexpected token" "script error message"

# Engine records carry the full shape, nulled where the format has no position.
assert-equal $records.0.file null "engine records have a null file"
assert-equal $records.0.column null "engine records have a null column"
assert-equal $records.0.log_line 2 "engine log_line matches line"

let errors = ($sample | aux-log-errors)
assert-equal ($errors | length) 2 "two error records"
assert-equal $errors.1.level "script error" "second error kept"

# `critical` is an error-level record: a log whose only diagnostic is CRITICAL
# must not come back empty from an errors query.
let critical_only = (["CRITICAL: Condition is true" "INFO: ok"] | str join "\n")
let criticals = ($critical_only | aux-log-errors)
assert-equal ($criticals | length) 1 "critical counts as an error"
assert-equal $criticals.0.level "critical" "critical level is preserved"

let file = ($env.TEMP | path join 'auxutilities-log-test.log')
$sample | save --raw --force $file
assert-equal ((aux-log-parse $file) | length) 4 "parse from path"
assert-equal ((aux-log-errors $file) | length) 2 "errors from path"

assert-equal ("no levels here" | aux-log-parse) [] "no matches"
assert-equal ("" | aux-log-errors) [] "empty input"

# A UTF-8 BOM must not disable level detection on line 1.
assert-equal (("\u{FEFF}ERROR: boom\nINFO: ok" | aux-log-errors) | length) 1 "BOM does not hide errors"

# --- D toolchain dialect ---

let dlog = ([
  'Building crutal ~master...'
  'source\app.d(12,5): Error: undefined identifier foo'
  '        foo();'
  '        ^^^'
  '  instantiated from here: template!(int)'
  'source\util.d(40): Warning: unused variable x'
  'source\core.d(7): Deprecation: use foo instead'
  'Error: linker command failed with exit code 1'
] | str join "\n")

let d = ($dlog | aux-log-parse --dialect d)
assert-equal ($d | length) 4 "four D records"
assert-equal $d.0.file 'source\app.d' "dmd file captured"
assert-equal $d.0.column 5 "dmd column captured"
assert-equal $d.0.level "error" "dmd level lowercased"
assert-true (($d.0.message | str starts-with 'undefined')) "dmd message starts with the diagnostic"
assert-true (($d.0.message | str contains 'instantiated from here')) "continuation and trace folded into the message"
assert-equal $d.0.line 12 "dmd source line, not the log line"
assert-equal $d.0.log_line 2 "log position kept separately"
assert-equal $d.1.column null "missing column is null"
assert-equal $d.1.line 40 "source line without a column"
assert-equal $d.2.level "deprecation" "deprecation level"
assert-equal $d.3.level "error" "bare dub error still parsed"
assert-equal $d.3.file null "bare dub error has no file"

assert-equal (($dlog | aux-log-errors --dialect d) | length) 2 "both d errors"

# --- streaming fold: a continuation on a chunk boundary ---

# The fold works in 1000-line chunks; a diagnostic on the last line of a chunk
# and its continuation on the first line of the next must still join.
let boundary = ((1..999 | each { |i| $"INFO: padding ($i)" }) | append 'ERROR: boundary boom')
let boundary = ($boundary | append '   at: _ready (b.gd:1)')
let boundary = ($boundary | append 'INFO: done')
let joined = ($boundary | str join "\n" | aux-log-parse)
let boom = ($joined | where { |r| $r.message | str contains 'boom' })
assert-equal ($boom | length) 1 "the diagnostic is one record"
assert-true (($boom.0.message | str contains 'b.gd:1')) "its continuation crossed the chunk boundary"
assert-equal $boom.0.line 1000 "the record keeps its log position"

let d_boundary = ((1..999 | each { |i| 'Building crutal ~master...' })
  | append 'source\app.d(77,3): Error: boom')
let d_boundary = ($d_boundary | append '        ^^^')
let d_joined = ($d_boundary | str join "\n" | aux-log-parse --dialect d)
assert-equal ($d_joined | length) 1 "one d record across the boundary"
assert-true (($d_joined.0.message | str contains '^^^')) "the caret folded across the boundary"
assert-equal $d_joined.0.line 77 "dmd source line kept"

# --- max-kb ---

let big_log = ($env.TEMP | path join 'auxutilities-log-big.log')
let big_body = ((1..1500 | each { |i| $"INFO: line ($i) padding padding padding" }) | str join "\n")
$big_body | save --raw --force $big_log
assert-raises { aux-log-parse $big_log --max-kb 1 } --match 'over --max-kb' "--max-kb refuses a log above the cap"
assert-equal ((aux-log-parse $big_log --max-kb 0) | length) 1500 "--max-kb 0 lifts the cap"
rm -f $big_log

# auto picks whichever grammar matched more lines.
assert-equal (($sample | aux-log-parse --dialect auto) | length) 4 "auto keeps engine logs intact"
assert-equal (($dlog | aux-log-parse --dialect auto) | length) 4 "auto detects a dub log"

# --- classification, empty inputs, and a dialect that matches nothing ---

# Binary is refused, not reported as a log that happens to have no diagnostics.
let binary_log = ($env.TEMP | path join 'auxutilities-log-binary.log')
cp (($env.FILE_PWD | path join 'fixtures' 'pot.png')) $binary_log
assert-raises { aux-log-parse $binary_log } --match 'not a text file' "a binary file raises"
assert-raises { aux-log-errors $binary_log } --match 'not a text file' "log-errors refuses binary too"
rm -f $binary_log

# An empty log really has no records: [] is correct here, not a masked failure.
let empty_log = ($env.TEMP | path join 'auxutilities-log-empty.log')
'' | save --force $empty_log
assert-equal (aux-log-parse $empty_log) [] "an empty file parses to nothing"
assert-equal ((aux-log-errors $empty_log) | length) 0 "an empty file has no errors"
rm -f $empty_log

# A grammar that matches no line yields [] — a successful build log is empty.
# What raises is a misspelled dialect name, above. `--dialect d` still parses
# DUB's bare `ERROR:` lines, so it is only text matching neither grammar that
# comes back empty.
assert-true ((($sample | aux-log-parse --dialect d) | length) >= 1) "d also parses bare level lines"
assert-equal ("plain text" | aux-log-parse --dialect d) [] "text matching neither grammar has no matches"
assert-equal ("plain text" | aux-log-parse --dialect auto) [] "auto with no matches is empty"
assert-equal ("plain text" | aux-log-errors --dialect d) [] "no DUB errors in plain text"

# A directory is not a log file.
assert-raises { aux-log-parse $env.TEMP } --match 'not a file'

assert-raises { "" | aux-log-parse --dialect klingon } --match 'unknown dialect'

rm -f $file
