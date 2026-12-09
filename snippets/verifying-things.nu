#!/usr/bin/env nu

# verifying-things.nu — parse-check Nushell, name-check docs and snippets, and
# keep INDEX.md honest, in one pre-commit pass.
#
# Copy a line into a REPL, or run the whole file for live examples against this
# repository. The only files written are two throwaway .nu files under
# $env:TEMP, removed before the end.
#     nu snippets/verifying-things.nu
#
# Lines containing <placeholders> are commented out: edit, then uncomment.
#
# The commands come from ../mod.nu. In a bare REPL:
#     use C:\workspace2\auxutilities\mod.nu *

use ../mod.nu *

const root = (path self | path dirname | path dirname)

# ============================================================
# --- 1. did my edit break the syntax?
# ============================================================
# One record per diagnostic: {file, severity, message, start, end}, with
# start/end as BYTE OFFSETS. An empty list means every file parsed clean.
# aux-nu-check [utilities/mod.nu]
# aux-nu-check [utilities/mod.nu utilities/search.nu]
print (aux-nu-check [($root | path join 'utilities' 'mod.nu')])   # []

# ============================================================
# --- 2. diagnostics, and what --limit actually means
# ============================================================
# `--limit N` is passed to `nu --ide-check`, whose integer is max_errors — a
# cap on diagnostics PER FILE, not a byte offset. `--limit 1` reports the first
# error only; it does not start reading at byte 1.
let broken = ($env.TEMP | path join 'snippet-broken.nu')
'export def broken [ {|a| }' | save -f $broken
print (aux-nu-check [$broken] --limit 1)
# one {file, severity: Error, message: "Unclosed delimiter.", start, end}
rm $broken

# ============================================================
# --- 3. --fail: a gate instead of a report
# ============================================================
# Without --fail, diagnostics are data. With it, any Error severity raises a
# one-line summary naming the first diagnostic — what a hook or an agent's
# "did I break it?" step wants.
# aux-nu-check [<files>] --fail
let bad = ($env.TEMP | path join 'snippet-bad.nu')
'export def bad [ {|a| }' | save -f $bad
let raised = (try {
    aux-nu-check [$bad] --fail
    'no raise'
  } catch { |e| $e.msg })
print $raised   # aux-nu-check: 4 errors in 1 file; first: ...: Unclosed delimiter. at 20-21
rm $bad

# ============================================================
# --- 4. every aux- name actually exists
# ============================================================
# Scan rule: comment lines are skipped; a .nu file is scanned line by line; a
# .md file only inside fenced `nu` blocks. So INDEX.md (tables, no fences)
# checks 0 names, while a snippet checks every line.
# aux-name-check [snippets/verifying-things.nu]
# aux-name-check [snippets/README.md]     # only its ```nu blocks
# aux-name-check [C:\workspace2\auxutilities\INDEX.md]   # 0 checked

# The one-line guard for the whole snippets tree. `path join` gives
# backslashes, which glob rejects, so flip them first.
let pattern = (($root | path join 'snippets' '*.nu') | str replace -a '\' '/')
let guard = (aux-name-check (glob $pattern))
print ($guard | select checked files)   # no unknown on a clean tree
if not ($guard.unknown | is-empty) { print $guard.unknown }
# A miss looks like {file, line, name}; --fail raises listing every one:
# aux-name-check (glob $pattern) --fail

# ============================================================
# --- 5. INDEX.md still describes the loaded commands
# ============================================================
# After adding, renaming or removing a command, the catalogue and the code
# must agree. Clean returns []; drift returns one {check, command?, expected?,
# actual?, detail?} per finding and raises unless --no-fail.
# aux-catalog-check
print (aux-catalog-check --no-fail)   # []

# ============================================================
# --- 6. the pre-commit habit, all three in one pass
# ============================================================
# Silence is success: nu-check returns [], name-check has no unknown, and
# catalog-check returns [] and does not raise. Any of them raises otherwise,
# so the block stops at the first failure.
# let nu_files = (glob ((($root | path join 'utilities' '*.nu') | str replace -a '\' '/'))
# aux-nu-check $nu_files --fail | ignore
# aux-name-check $nu_files --fail | ignore
# aux-name-check (glob ($pattern | str replace 'snippets' 'docs')) --fail | ignore
# aux-catalog-check
# print 'snippets and docs clean'

# Live summary over a representative slice (all of utilities spawns one
# `nu --ide-check` per file, so a hook should pass the changed files instead).
let sample = [
  ($root | path join 'utilities' 'run.nu')
  ($root | path join 'utilities' 'nucheck.nu')
  ($root | path join 'utilities' 'namecheck.nu')
]
let summary = {
  diagnostics: (aux-nu-check $sample | length)
  snippet_files: $guard.files
  unknown_names: ($guard.unknown | length)
  catalog_findings: ((aux-catalog-check --no-fail) | length)
}
print $summary

# Notes:
# - aux-nu-check spawns one `nu --ide-check` per file: pass the files you
#   changed, not the whole tree, when it sits in a hook.
# - `--limit` caps diagnostics per file (max_errors), so a low value can hide
#   the second and later errors in a badly broken file. Keep the default 100.
