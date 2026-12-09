#!/usr/bin/env nu

# app-lifecycle.nu — is it running, what pid, is its port up, wait for it, stop
# it (dry-run first).
#
# Copy a line into a REPL, or run the whole file for live examples. Nothing here
# kills a process: the stop sections are commented out, and the one live stop
# call is a --dry-run against a name that does not exist.
#     nu snippets/app-lifecycle.nu
#
# Lines containing <placeholders> are commented out: edit, then uncomment.
#
# The commands come from ../mod.nu. In a bare REPL:
#     use C:\workspace2\auxutilities\mod.nu *

use ../mod.nu *

# ============================================================
# --- 1. is it running, and what is its pid?
# ============================================================
# Name matching is a case-insensitive regex against the whole name.
# aux-process-find <name>
# aux-process-find <name> | get pid
print (aux-process-find nu | select pid ppid name | first 3)

# Two copies of the same exe differ only by arguments: search the command line.
# aux-process-find <name> --cmdline '<regex>'

# ============================================================
# --- 2. is its port up, and who owns it?
# ============================================================
# aux-port-check <port>
print (aux-port-check 8080 | select listening protocol process)

# ============================================================
# --- 3. wait for the port instead of sleeping
# ============================================================
# Raises on timeout; use it right after Start-Process.
# aux-wait-for-port <port> --timeout 15 --interval 250
try { aux-wait-for-port 8080 --timeout 0 } catch { print "8080 not listening" }

# ============================================================
# --- 4. did the webview actually load?
# ============================================================
# Counts msedgewebview2 descendants: zero after a launch is a failure signal.
# aux-webview-children <pid>

# ============================================================
# --- 5. stop it: dry-run first, always
# ============================================================
# The dry run resolves the match set and the blocked rows without killing.
# aux-process-stop-name <name> --dry-run
print (aux-process-stop-name 'aux-no-such-process' --dry-run | select matched stopped)

# Then the real thing. --tree also stops descendants.
# aux-process-stop-name <name> --tree

# By pid, when you already have one:
# aux-process-stop-tree <pid> --dry-run
# aux-process-stop-tree <pid>

# ============================================================
# --- 6. look before you kill
# ============================================================
# Direct children vs the whole subtree:
# aux-process-children <pid>
# aux-process-tree <pid>

# Notes:
# - aux-process-stop-name refuses an empty or match-everything pattern and
#   never targets this process, its ancestors, or OS-critical names; those rows
#   come back in `blocked` instead of being killed.
# - aux-process-stop-tree refuses pid 0-4 and protected names.
# - A pid can be recycled between listing and killing; the stop commands
#   re-check the live name before acting.
