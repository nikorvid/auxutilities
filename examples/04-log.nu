#!/usr/bin/env nu

# Demonstrates log parsing for both grammars: aux-log-parse (engine, d, auto)
# and aux-log-errors, over fixture logs written to temp.
# README: 04-log.nu — parse engine and DMD logs, with file/line/column and errors only.
# Parse-time form of `$env.FILE_PWD`, so the example runs from any directory.
const here = (path self | path dirname)
const repo = ($here | path dirname)
use ($repo | path join 'mod.nu') *

let root = ($env.TEMP | path join $"aux-example-log-(random uuid)" | path expand)
mkdir $root
let engine = ($root | path join 'engine.log')
let dlog = ($root | path join 'build.log')

"INFO: boot\nWARNING: low memory\nERROR: texture missing\n    at: res://art/icon.png\nSCRIPT ERROR: script crashed\n" | save -f $engine
"source\\app.d(12,5): Error: undefined identifier foo\nsource\\app.d(20,9): Warning: unused variable bar\nError: link step failed\n" | save -f $dlog

print '== aux-log-parse: engine log (at: lines fold into the record above) =='
aux-log-parse $engine | print

print '== aux-log-errors: engine log, error level only ("error" matches "script error") =='
aux-log-errors $engine | print

print '== aux-log-parse --dialect d: file, source line and column =='
aux-log-parse $dlog --dialect d | print

print '== aux-log-parse --dialect auto: picks whichever grammar matches more =='
aux-log-parse $dlog --dialect auto | select level message line file column | print

print '== aux-log-parse: piped text works too, with no temporary file =='
"ERROR: from a pipeline\nINFO: still parsed\n" | aux-log-parse | print

rm -rf $root
