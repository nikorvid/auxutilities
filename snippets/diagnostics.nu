#!/usr/bin/env nu

# diagnostics.nu — what is missing on this machine, which capability can work.
#
# Copy a line into a REPL, or run the whole file for live results. It only
# inspects; nothing is installed or launched.
#     nu snippets/diagnostics.nu
#
# The commands come from ../mod.nu. In a bare REPL:
#     use C:\workspace2\auxutilities\mod.nu *

use ../mod.nu *

# ============================================================
# --- 1. overall readiness
# ============================================================
# `ready` is true when every core tool resolves and this Nushell meets the
# version floor. A missing tool is a row, never an error.
let report = (aux-deps-check)
print ($report | select ready missing)
print ($report.tools | select name found path)

# ============================================================
# --- 2. can one capability work here?
# ============================================================
# Capabilities: git, process, port, win32, screenshot, native.
# Asking for one makes its tools required, so this answers "can I do X today?".
# aux-deps-check --only [port win32] | get ready
# aux-deps-check --only [screenshot]

print $report.nushell

# The installed version against the minimum, as -1 / 0 / 1:
# aux-semver-compare (version).version '0.106'

# ============================================================
# --- 3. which tools resolve, and where
# ============================================================
# aux-tool-check --tools [nu git cargo dmd]
print (aux-tool-check | select tool found external path)

# ============================================================
# --- 4. capability -> commands that need it
# ============================================================
# native      none (search, text, log, catalog, asset lint)
# git         aux-git-root / -branch / -changed / -log
# process     aux-process-*   (PowerShell + taskkill)
# port        aux-port-check, aux-wait-for-port   (netstat)
# win32       aux-window-*, aux-menu-click, aux-dialog-*, aux-mouse-click
# screenshot  aux-shot-diff   (ImageMagick's magick)

# ============================================================
# --- 5. install hints for whatever is absent
# ============================================================
# $report.install_hints   # {tool: hint} for the absent tools only
print $report.install_hints

# ============================================================
# --- 6. build environment
# ============================================================
# The host toolchain's linker lives in MSYS2's UCRT bin, which is not on PATH
# by default. aux-rust-path errors when MSYS2 is absent; the try keeps this
# diagnostic usable either way.
print (try { aux-rust-path } catch { "MSYS2 UCRT bin not found: Rust gnu builds will not link" })

# Run cargo with the linker on PATH:
# aux-with-rust-env { ^cargo build }
# aux-with-path <dir> { ^dub build }

# ============================================================
# --- 7. find the command for a task
# ============================================================
# aux-find-command 'port'
# aux-find-command 'diff'
