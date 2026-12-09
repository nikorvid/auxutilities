#!/usr/bin/env nu

# An end-to-end agent loop on this repository, read-only on tracked files:
#   aux-grep            find the definition of a symbol
#   aux-file-excerpt    pull the exact lines around that hit (an edit anchor)
#   aux-text-squeeze    normalise the anchor text before copying it into an edit
#   aux-file-backup     back up the working copy before changing it
#   aux-file-normalize  pre-edit check (--dry-run) of the line endings
#   aux-git-changed     confirm the edit in a throwaway clone of the file
#
# Every write happens to a copy under $env:TEMP. The tracked source is hashed
# before and after, so the final `tracked_unchanged: true` is a real check, not
# a promise.
# README: 08-workflow.nu — grep → excerpt → backup → guarded edit → git status.
# Parse-time form of `$env.FILE_PWD`, so the example runs from any directory.
const here = (path self | path dirname)
const repo = ($here | path dirname)
use ($repo | path join 'mod.nu') *

const symbol = 'export def aux-grep'

let source = ($repo | path join 'utilities' 'search.nu')
let before = (open --raw $source | hash sha256)

print $"== aux-grep: find '($symbol)' in the library =="
let hits = (aux-grep $symbol ($repo | path join 'utilities') --ext [nu])
$hits | select file line text | print
if ($hits | is-empty) { error make { msg: 'symbol not found; the example needs updating' } }
let hit = ($hits | get 0)

let root = ($env.TEMP | path join $"aux-example-workflow-(random uuid)" | path expand)
mkdir ($root | path join 'work')
let copy = ($root | path join 'search.nu')
open --raw $hit.file | save -f $copy

print '== aux-file-excerpt: the exact anchor, using the grep line number =='
let excerpt = (aux-file-excerpt $copy --line $hit.line --context 2)
$excerpt | print

print '== aux-text-squeeze: collapse the anchor text before quoting it in an edit =='
let anchor = ($excerpt | get text | str join ' ')
aux-text-squeeze $anchor | print

print '== aux-file-backup --dry-run: plan before touching the working copy =='
(aux-file-backup $copy --dry-run) | to nuon | print

print '== aux-file-backup: write search.nu.bak, verified byte count =='
(aux-file-backup $copy) | to nuon | print

print '== aux-file-normalize lf --dry-run: pre-edit line-ending check, no write =='
(aux-file-normalize $copy lf --dry-run) | to nuon | print

# Make the guarded edit in a throwaway git repo so aux-git-changed has a
# baseline. Only the temp copy is committed, then modified.
let work = ($root | path join 'work')
open --raw $copy | save -f ($work | path join 'search.nu')
git -C $work init -q
git -C $work config user.email 'example@example.invalid'
git -C $work config user.name 'auxutilities example'
git -C $work add search.nu
git -C $work commit -q -m 'baseline copy'
let edited = (open --raw ($work | path join 'search.nu'))
$edited | str replace $symbol ($symbol + ' # reviewed by example') | save -f ($work | path join 'search.nu')

print '== aux-git-changed: the edit as git sees it (temp repo, not this one) =='
aux-git-changed $work | print

let after = (open --raw $source | hash sha256)
print {tracked_source: ($source | path relative-to $repo), tracked_unchanged: ($before == $after)}

rm -rf $root
