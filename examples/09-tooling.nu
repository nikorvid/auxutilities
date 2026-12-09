#!/usr/bin/env nu

# Demonstrates the tooling lane: aux-run (argv child + captured streams),
# aux-time (wall-clock closure timing), aux-ps (a temp PowerShell script and
# the `--` rule for dash-prefixed arguments), aux-nu-check (parse this repo's
# own module), aux-name-check (catalogue names used by snippets/) and
# aux-doc-samples (run the fenced `nu` blocks in SKILL.md).
# README: 09-tooling.nu — run, time, and check PowerShell, Nushell and docs.
# Parse-time form of `$env.FILE_PWD`, so the example runs from any directory.
const here = (path self | path dirname)
const repo = ($here | path dirname)
use ($repo | path join 'mod.nu') *

let root = ($env.TEMP | path join $"demo-tooling-(random uuid)" | path expand)
mkdir $root

print '== aux-run: argv list, captured exit and streams =='
(aux-run [$nu.current-exe '--no-config-file' '-c' 'print "hello from aux-run"'])
| select command exit ok stdout | print

print '== aux-run: a non-zero exit is a result, not a raise =='
(aux-run [$nu.current-exe '--no-config-file' '-c' 'exit 4'])
| select exit ok timed_out | print

print '== aux-time: wall-clock milliseconds around a short sleep =='
(aux-time { sleep 50ms }) | to nuon | print

print '== aux-ps: run a temp script; `--` keeps -Verify for the script =='
let ps_script = ($root | path join 'demo-flags.ps1')
'param([switch]$Verify)
if ($Verify) { "verified" } else { "no-flag" }
' | save -f $ps_script
(aux-ps $ps_script -- -Verify) | select script exit ok stdout | print

print '== aux-nu-check: parse the repository search module (no diagnostics) =='
let diagnostics = (aux-nu-check [($repo | path join 'utilities' 'search.nu')])
print {diagnostics: ($diagnostics | length)}

print '== aux-name-check: aux- names used by snippets/ are all catalogued =='
(aux-name-check (glob ($repo | path join 'snippets' '*.nu' | str replace --all '\' '/')))
| select checked files unknown | print

print '== aux-doc-samples: run the nu fences in SKILL.md =='
(aux-doc-samples [($repo | path join 'SKILL.md')])
| select files checked skipped results | print

rm -rf $root
