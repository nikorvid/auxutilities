#!/usr/bin/env nu

# edit-safely.nu — get the exact line for an edit anchor, and check line
# endings before you touch the file.
#
# Copy a line into a REPL, or run the whole file for live examples against this
# repository:
#     nu snippets/edit-safely.nu
#
# Lines containing <placeholders> are commented out: edit, then uncomment.
#
# The commands come from ../mod.nu. In a bare REPL:
#     use C:\workspace2\auxutilities\mod.nu *

use ../mod.nu *

const root = (path self | path dirname | path dirname)

# ============================================================
# --- 1. check line endings BEFORE editing
# ============================================================
# A CRLF file needs "\r" re-added to any excerpt you paste back. A lone CR also
# shows up as `char cr`, so this is a fast "any CR at all?" probe.
# let target = "<path>"
let target = ($root | path join 'utilities' 'port.nu')
print $"($target): contains CR = ((open --raw $target | str contains (char cr)))"

# Ask the normalizer what it would change. It writes nothing with --dry-run and
# reports whether the file is already uniform LF/CRLF.
print (aux-file-normalize $target lf --dry-run)

# ============================================================
# --- 2. the exact text for an edit anchor, by line number
# ============================================================
# Text is returned UNTRIMMED, so indentation survives into the edit. Line
# numbers come 1-based straight from aux-grep.
# aux-file-excerpt <path> --line <n> --context 2
print (aux-file-excerpt $target --line 1 --context 2)

# ============================================================
# --- 3. the anchor, by pattern, when you do not know the line
# ============================================================
# The first match is the anchor; --context widens the window in both directions.
# aux-file-excerpt <path> --pattern '<regex>' --context 3
print (aux-file-excerpt $target --pattern 'export def' --context 2)

# ============================================================
# --- 4. chain grep -> excerpt without retyping anything
# ============================================================
# `line` is 1-based from both commands, so this is mechanical:
# let hit = (aux-grep '<pattern>' <path> --ext [nu] | get 0)
# aux-file-excerpt $hit.file --line $hit.line --context 2

let hit = (aux-grep 'export use' $root --ext [nu] | where file =~ 'utilities.mod.nu' | get 0)
print (aux-file-excerpt $hit.file --line $hit.line --context 2)

# ============================================================
# --- 5. back up before a risky rewrite
# ============================================================
# Dry run first: reports the target, whether a .bak exists, and the byte count.
# aux-file-backup <path> --dry-run
# aux-file-backup <path>            # refuses to clobber an existing .bak
print (aux-file-backup $target --dry-run)

# ============================================================
# --- 6. normalize, only when you mean it
# ============================================================
# No backup is taken by the normalizer: call aux-file-backup first if needed.
# It refuses UTF-16 rather than silently transcoding, and preserves a UTF-8 BOM.
# aux-file-normalize <path> crlf
# aux-file-normalize <path> lf

# Pitfall: do not retype the anchor from a trimmed display. Copy the `text`
# field verbatim, and when the file is CRLF re-add the "\r" the excerpt drops.
