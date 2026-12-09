#!/usr/bin/env nu

# repo-state.nu — what changed, staged vs unstaged, recent commits.
#
# Copy a line into a REPL, or run the whole file for live examples against this
# repository:
#     nu snippets/repo-state.nu
#
# Every command takes an optional repository path; it defaults to $env.PWD.
#
# The commands come from ../mod.nu. In a bare REPL:
#     use C:\workspace2\auxutilities\mod.nu *

use ../mod.nu *

let root = (aux-git-root)

# ============================================================
# --- 1. where am I?
# ============================================================
print (aux-git-root)
print (aux-git-branch)

# ============================================================
# --- 2. what changed?
# ============================================================
# `{status, staged, file, old}` records, parsed from NUL-separated porcelain, so
# renames, spaces and non-ASCII paths survive intact.
let changed = (aux-git-changed)
print ($changed | length)
print $changed

# ============================================================
# --- 3. staged vs unstaged
# ============================================================
# `staged` is true when the change is in the index; conflicts are not staged.
print ($changed | where { |r| $r.staged })
print ($changed | where { |r| not $r.staged })

# Untracked files show status "??"; a rename carries the old path in `old`.
print ($changed | where { |r| $r.status == '??' })
print ($changed | where { |r| $r.old != null })

# The staged list can also be read straight from the index:
# aux-git-changed --staged

# ============================================================
# --- 4. recent commits
# ============================================================
# aux-git-log --count 10
print (aux-git-log --count 5)

# ============================================================
# --- 5. is it dirty? (a single boolean)
# ============================================================
print (not (($changed | length) == 0))

# ============================================================
# --- 6. another repository
# ============================================================
# aux-git-changed <path>
# aux-git-log <path> --count 3
