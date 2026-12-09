#!/usr/bin/env nu

# catalogue.nu — treat INDEX.md as data: parse it, search it by intent, and
# verify it still matches the loaded commands.
#
# Copy a line into a REPL, or run the whole file for live checks against this
# repository:
#     nu snippets/catalogue.nu
#
# Every `aux-` name used across snippets/ is checked against the catalogue by
# the guard in README.md (section "Command guard"); all of them resolve.
#
# The commands come from ../mod.nu. In a bare REPL:
#     use C:\workspace2\auxutilities\mod.nu *

use ../mod.nu *

# Live examples use the repository this file lives in, not the launch cwd.
const root = (path self | path dirname | path dirname)

# ============================================================
# --- 1. the catalogue as data
# ============================================================
# One record per INDEX.md row: {command, module, signature, description}.
# This is the machine-readable view of the table an agent normally reads.
let catalog = (aux-catalog)
print {rows: ($catalog | length), modules: ($catalog.module | uniq | length)}
print ($catalog | select command module | first 5)

# ============================================================
# --- 2. one command's row
# ============================================================
# Pick the row by command name; the signature is the documented one, so it
# doubles as a quick "how do I call this?" lookup.
print ($catalog | where command == 'aux-grep' | get 0)

# Only the commands in one module:
# aux-catalog | where module == 'utilities/win32.nu' | get command

# ============================================================
# --- 3. find a command by intent, not by name
# ============================================================
# aux-find-command matches names, descriptions, signatures and modules, with a
# few intent aliases (kill, server, callers, image, where-used) resolved first.
print (aux-find-command 'screenshot' | select command module)

# aux-find-command 'kill'      # stop/cleanup commands
# aux-find-command 'server'    # port + wait
# aux-find-command 'callers'   # reference search

# ============================================================
# --- 4. verify INDEX.md against the loaded commands
# ============================================================
# A clean check returns an empty list; drift raises. --no-fail returns the
# drift records instead, which is what a script should collect.
let drift = (aux-catalog-check --no-fail)
print {problems: ($drift | length)}

# On drift, each record is {check, command, expected, actual, detail}:
# aux-catalog-check --no-fail | select check command detail

# CI-style gate: this raises on any drift, including a missing row, a duplicate
# export or a signature that differs from INDEX.md by type or default.
# aux-catalog-check

# ============================================================
# --- 5. command guard: every aux- name in snippets/ must exist
# ============================================================
# The same idea as the example-coverage check: collect every `aux-` token from
# the snippet files, then diff it against the catalogue. `aux-process-*` style
# families are expanded to a prefix match instead of being reported as misses.
let known = (aux-catalog | get command)
let used = (
  ls (($root | path join 'snippets' '*.nu') | into glob)
  | each { |f|
      open --raw $f.name
      | parse -r '(aux-[a-z0-9-]+)(\*?)'
      | each { |m| if $m.capture1 == '*' { $m.capture0 + '*' } else { $m.capture0 } }
    }
  | flatten
)
let unresolved = ($used | where { |n|
    let prefix = ($n | str replace '*' '')
    if ($n | str ends-with '*') {
      ($known | where { |k| $k | str starts-with $prefix } | is-empty)
    } else {
      $n not-in $known
    }
  }
  | uniq
  | sort
)
print {names: ($used | uniq | length), unresolved: $unresolved}

# A miss is a typo or a stale name: fix the snippet, not the guard.
if not ($unresolved | is-empty) {
  error make { msg: $"unknown aux- names in snippets/: ($unresolved | str join ', ')" }
}
