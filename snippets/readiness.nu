#!/usr/bin/env nu

# readiness.nu — can this machine do X today? One row per capability, plus the
# Nushell version floor and the tool behind each family.
#
# Copy a line into a REPL, or run the whole file for live results. It only
# inspects: nothing is installed, launched or changed.
#     nu snippets/readiness.nu
#
# install hints, per-tool paths and the full tool table live in diagnostics.nu;
# this file is the per-capability gate an agent checks before choosing a plan.
#
# The commands come from ../mod.nu. In a bare REPL:
#     use C:\workspace2\auxutilities\mod.nu *

use ../mod.nu *

# ============================================================
# --- 1. one capability at a time
# ============================================================
# `--only` makes that capability's tools required, so `ready` answers exactly
# "will the commands for this capability work here?". Missing tools are rows.
let port = (aux-deps-check --only [port])
print ($port | select ready missing)
print ($port.tools | select name found capabilities)

# ============================================================
# --- 2. the whole matrix in one table
# ============================================================
# Capabilities: git, process, port, win32, screenshot, native. `native` has no
# external tool, so it is always ready when Nushell itself is usable.
let caps = [git process port win32 screenshot native]
$caps | each { |cap|
  let r = (aux-deps-check --only [$cap])
  {
    capability: $cap
    ready: $r.ready
    missing: ($r.missing | str join ', ')
    tools: ($r.tools.name | str join ', ')
  }
}

# ============================================================
# --- 3. the Nushell version floor
# ============================================================
# The library needs 0.106 (`parse --regex` nulls); `aux-semver-compare` compares
# dotted numeric versions numerically and returns -1, 0 or 1.
let deps = (aux-deps-check)
let floor = ($deps.nushell.minimum)
let cmp = (aux-semver-compare (version).version $floor)
{
  installed: (version).version
  minimum: $floor
  comparison: $cmp
  meets_floor: ($cmp >= 0)
}

# The numeric comparison catches what a string compare gets wrong:
# aux-semver-compare '0.99' '0.106'   # => -1, because 99 < 106

# ============================================================
# --- 4. what a capability gates
# ============================================================
# `used_by` is the reverse dependency map: the commands that fail at spawn when
# the tools behind that capability are absent.
# aux-deps-check --only [screenshot] | get tools.0.used_by
print ($deps.tools | where { |t| 'screenshot' in $t.capabilities } | get used_by | flatten | uniq)

# ============================================================
# --- 5. block a plan on one capability
# ============================================================
# A screenshot-diff workflow needs magick; accept/capture work without it, so
# gate only the step that actually diffs.
let shot = (aux-deps-check --only [screenshot])
if not $shot.ready {
  print $"screenshot diff unavailable; install: ($shot.install_hints | to nuon)"
} else {
  print 'screenshot diff available'
}

# Process cleanup needs taskkill + PowerShell, port checks need netstat:
# if (aux-deps-check --only [process]).ready { ... }
