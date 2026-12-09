#!/usr/bin/env nu

use _assert.nu *
use ../utilities/git.nu *

let repo = ($env.TEMP | path join 'auxutilities-git-test')
if ($repo | path exists) {
    rm -r $repo
}
mkdir $repo

assert-equal (^git init -q $repo | complete | get exit_code) 0 "git init"
^git -C $repo config user.email 'test@example.com' | ignore
^git -C $repo config user.name 'test' | ignore

"hello" | save --force ($repo | path join 'note.txt')

let changed = (aux-git-changed $repo)
assert-equal ($changed | length) 1 "one changed file"
assert-equal $changed.0.status "??" "untracked status"
assert-equal $changed.0.file "note.txt" "file name"
assert-equal $changed.0.staged false "untracked is not staged"

^git -C $repo add -A | ignore
^git -C $repo commit -qm 'first' | ignore
"café" | save --force ($repo | path join 'café.txt')
^git -C $repo add -A | ignore
^git -C $repo mv 'note.txt' 'renamed note.txt' | ignore

let after = (aux-git-changed $repo)
let renamed = ($after | where status == 'R')
assert-equal ($renamed | length) 1 "rename detected"
assert-equal $renamed.0.file 'renamed note.txt' "new path is raw, not quoted"
assert-equal $renamed.0.old 'note.txt' "old path kept"
assert-true (($after | where file == 'café.txt' | length) == 1) "non-ascii path survives"

let staged = (aux-git-changed $repo --staged)
assert-true (($staged | length) >= 1) "staged list is non-empty"
assert-true (($staged | all { |r| $r.staged })) "every staged row is staged"

let branch = (aux-git-branch $repo)
assert-true ($branch in ['main' 'master']) "branch name"

^git -C $repo commit -qm 'second' | ignore
let log = (aux-git-log $repo --count 2)
assert-equal ($log | length) 2 "two commits"
assert-equal $log.0.subject 'second' "newest first"
assert-true (($log.0.hash | str length) >= 7) "short hash"

let root = (aux-git-root $repo)
assert-true ($root | str ends-with 'auxutilities-git-test') "git root"

# A commit subject may contain a tab; %h\t%s still splits on the first tab only.
^git -C $repo commit -q --allow-empty -m "subject with\ttab and more" | ignore
let tabbed = (aux-git-log $repo --count 1)
assert-equal $tabbed.0.subject "subject with\ttab and more" "tab in subject survives"

# --- conflicted file: reported as unmerged, not staged ---
let conflict = ($env.TEMP | path join 'auxutilities-git-conflict-test')
if ($conflict | path exists) { rm -r $conflict }
mkdir $conflict
assert-equal (^git init -q $conflict | complete | get exit_code) 0 "conflict repo init"
^git -C $conflict config user.email 'test@example.com' | ignore
^git -C $conflict config user.name 'test' | ignore
'base' | save --raw --force ($conflict | path join 'f.txt')
^git -C $conflict add -A | ignore
^git -C $conflict commit -qm base | ignore
let base_branch = (^git -C $conflict branch --show-current | str trim)
^git -C $conflict checkout -qb side | ignore
'side' | save --raw --force ($conflict | path join 'f.txt')
^git -C $conflict commit -qam side | ignore
^git -C $conflict checkout -q $base_branch | ignore
'main' | save --raw --force ($conflict | path join 'f.txt')
^git -C $conflict commit -qam main | ignore
^git -C $conflict merge side | complete | ignore
let conflicted = (aux-git-changed $conflict)
let unmerged = ($conflicted | where status == 'UU')
assert-equal ($unmerged | length) 1 "conflict appears as UU"
assert-equal $unmerged.0.staged false "a conflict is not a staged change"
rm -r $conflict

# --- empty repo: no commits, no changes ---
let empty = ($env.TEMP | path join 'auxutilities-git-empty-test')
if ($empty | path exists) { rm -r $empty }
mkdir $empty
^git init -q $empty | complete | ignore
assert-equal (aux-git-changed $empty | length) 0 "empty repo has no changes"
assert-equal (aux-git-changed $empty --staged | length) 0 "empty repo has no staged changes"
rm -r $empty

# `staged` is a switch, so the old positional form must not parse.
let modnu = (($env.FILE_PWD | path dirname | path join 'mod.nu') | str replace --all '\' '/')
assert-parse-fails $"use '($modnu)' *; aux-git-changed . true"

let outside = ($env.TEMP | path join 'auxutilities-not-a-repo')
if ($outside | path exists) { rm -r $outside }
mkdir $outside
assert-raises { aux-git-root $outside } --match 'not a git repository'
