#!/usr/bin/env nu

# logs.nu — parse a dub build, keep only the errors, find the first failure.
#
# Copy a line into a REPL, or run the whole file for live examples. The live
# example pipes a two-line sample log in, so no build is required.
#     nu snippets/logs.nu
#
# Lines containing <placeholders> are commented out: edit, then uncomment.
#
# The commands come from ../mod.nu. In a bare REPL:
#     use C:\workspace2\auxutilities\mod.nu *

use ../mod.nu *

# ============================================================
# --- 1. parse a dub build straight off the pipe
# ============================================================
# `auto` runs both grammars and keeps whichever matched more lines, which is
# what a dub log needs: one bare `Error:` plus positioned DMD lines.
# dub build o+e>| aux-log-parse --dialect auto
# dub build o+e>| aux-log-errors --dialect d

# ============================================================
# --- 2. parse a saved log
# ============================================================
# aux-log-parse <path> --dialect auto
# aux-log-errors <path> --dialect d

# ============================================================
# --- 3. only the errors
# ============================================================
# Levels are lowercase, so `error` also matches `SCRIPT ERROR`.
# aux-log-errors <path> --dialect auto | select level message file line

# Live shape, without a build:
"source\\app.d(12,5): Error: undefined identifier foo
Error: linker failed"
| aux-log-errors --dialect d

# ============================================================
# --- 4. the first failure, and only that
# ============================================================
# aux-log-errors <path> --dialect auto | first 1 | get 0
# dub build o+e>| aux-log-errors --dialect d | first 1

# ============================================================
# --- 5. failures grouped by source file
# ============================================================
# DMD records carry a real `file`; DUB's own bare lines have null.
# aux-log-errors <path> --dialect d
# | where file != null
# | group-by file

# ============================================================
# --- 6. big logs
# ============================================================
# --max-kb defaults to 2048 and guards against a mistyped path; 0 removes it.
# aux-log-errors <path> --max-kb 0

# Notes:
# - `line` is the source line when the format carries one (DMD does) and the
#   log line otherwise; `log_line` is always the position in the log.
# - Continuation lines (`at: ...`, indented carets, `instantiated from here`)
#   fold into the record above, so `message` holds the whole diagnostic.
# - The file is streamed, never read whole.
