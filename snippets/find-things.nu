#!/usr/bin/env nu

# find-things.nu — where a symbol is defined, where it is called, which files
# mention it.
#
# Copy a line into a REPL, or run the whole file for live examples against this
# repository:
#     nu snippets/find-things.nu
#
# Lines containing <placeholders> are commented out on purpose: edit the path
# or pattern, then uncomment. Everything uncommented below runs as written.
#
# The commands come from ../mod.nu. In a bare REPL:
#     use C:\workspace2\auxutilities\mod.nu *

use ../mod.nu *

# Live examples use the repository this file lives in, not the launch cwd.
const root = (path self | path dirname | path dirname)

# ============================================================
# --- 1. where is a symbol defined?
# ============================================================
# Anchor on the declaration, not the name: `export def name` only matches the
# definition, so a call site cannot be mistaken for it.
# aux-grep 'export def <name>' <path> --ext [nu]

print (aux-grep 'export def aux-port-check' $root --ext [nu])

# ============================================================
# --- 2. where is it called?
# ============================================================
# The bare name matches calls, definitions, docs and tests in one pass.
# aux-grep '<name>' <path> --ext [nu]

print (aux-grep 'aux-port-check' $root --ext [nu])

# Only outside the module that defines it:
# aux-grep '<name>' <path> --ext [nu]
# | where file != <path-to-defining-module>

# ============================================================
# --- 3. which files mention it?
# ============================================================
# Collapse the hits to distinct paths; `uniq` needs the sorted records first.
print (aux-grep 'aux-port-check' $root --ext [nu]
| get file
| uniq)

# ============================================================
# --- 4. how many hits, without the records?
# ============================================================
# aux-grep-count '<pattern>' <path> --ext [nu]
print (aux-grep-count 'aux-grep' $root --ext [nu])

# ============================================================
# --- 5. narrow the search
# ============================================================
# Case-insensitive, several extensions, a single file instead of a tree:
# aux-grep '<pattern>' <path> --ext [d nu] --ignore-case
# aux-grep '<pattern>' <path/to/one/file.d>

# Skip the 2 MB cap only when you mean to read a huge file:
# aux-grep '<pattern>' <path> --max-kb 0

# ============================================================
# --- 6. or find the command by intent, not by name
# ============================================================
# aux-find-command matches command names, descriptions, signatures and modules.
# aux-find-command '<word>'

print (aux-find-command 'screenshot')
