# Dependency checks for the external tools auxutilities actually calls.
#
# The list mirrors the real call sites: `git` (git.nu), PowerShell through
# `ps-exe` (win32.nu and the command-line process lookup), `netstat.exe` and
# `taskkill.exe` through `win-exe` (port.nu, process.nu), and ImageMagick
# `magick` (shot.nu). Nothing here is Coreutils.

use internal.nu [ps-exe win-exe]

# First real (non-builtin) executable path for a command, or null.
#
# `which` also reports Nushell built-ins, so filter to rows with a real path.
def external-path [name: string] {
  let hits = (which $name | where { |row| not ($row.path | is-empty) })
  if ($hits | is-empty) { null } else { $hits.0.path }
}

# Run one of the internal.nu resolvers; a missing tool is a null path, not an
# error. This is the whole point of the command: `ps-exe` and `win-exe` raise,
# and `aux-deps-check` must not.
def resolved-path [resolve: closure] {
  try { do $resolve } catch { null }
}

# One tool row. `found` and `path` always agree, so a caller never has to
# interpret an empty string.
def tool-row [name: string, path: any, used_by: list<string>, core: bool] {
  {
    name: $name
    found: ($path != null)
    path: $path
    used_by: $used_by
    core: $core
  }
}

# Install hints, keyed by tool name. Only tools that are absent from the report
# contribute a hint.
const hints = {
  git: "winget install Git.Git (or your platform's package manager)"
  powershell: "PowerShell ships with Windows; elsewhere install PowerShell 7 (winget install Microsoft.PowerShell)"
  magick: "winget install ImageMagick.ImageMagick.Q16-HDRI (or your platform's package manager)"
}

# Oldest Nushell this library works on. `path self` (used in catalog.nu,
# process.nu and win32.nu) needs 0.101, and log.nu relies on `parse --regex`
# returning null for an unmatched optional group, which landed in 0.106.
const min_nu_version = "0.106"

# Numeric components of a dotted version. Missing or non-numeric parts are
# treated as 0, so `0.106.0` and `0.106` compare equal.
def semver-parts [v: string] {
  $v
  | str trim
  | split row '.'
  | each { |part|
      let parsed = ($part | parse --regex '^(?<n>\d+)')
      if ($parsed | is-empty) { 0 } else { $parsed.0.n | into int }
    }
}

# Compare two dotted numeric versions: -1 when a < b, 0 when equal, 1 when a > b.
#
# Compares component by component as integers, so `0.99` is older than `0.106`
# and `1.0` is newer than `0.117` (string comparison gets both wrong).
#
# # Example
# > aux-semver-compare '0.99' '0.106'
# # => -1
export def aux-semver-compare [a: string, b: string]: nothing -> int {
  let pa = (semver-parts $a)
  let pb = (semver-parts $b)
  let count = ([($pa | length) ($pb | length)] | math max)
  mut verdict = 0

  for i in 0..<$count {
    if $verdict == 0 {
      let x = (if $i < ($pa | length) { $pa | get $i } else { 0 })
      let y = (if $i < ($pb | length) { $pb | get $i } else { 0 })
      if $x < $y { $verdict = -1 } else if $x > $y { $verdict = 1 }
    }
  }
  $verdict
}

# Report which external tools resolve, which commands need them, whether
# anything mandatory for this OS is missing, and whether this Nushell is new
# enough to run the library.
#
# "Core" means the library cannot promise its advertised behaviour on this OS:
# git everywhere; PowerShell, netstat and taskkill on Windows (they are Windows
# built-ins). ImageMagick is optional - only `aux-shot-diff` needs it. An absent
# tool is a row with `found: false`, never an error.
#
# `ready` is true only when no core tool is missing *and* `nushell.meets_min`
# is true, so a host below the version floor is never reported ready.
#
# # Example
# > aux-deps-check
# # => {ready: true, tools: [...], missing: [], install_hints: {}, nushell: {...}}
export def aux-deps-check []: nothing -> record {
  let on_windows = (($nu.os-info.name) == 'windows')

  let tools = [
    (tool-row 'git' (external-path 'git') [
      'aux-git-root' 'aux-git-branch' 'aux-git-changed' 'aux-git-log'
    ] true)
    (tool-row 'powershell' (resolved-path { ps-exe }) [
      'aux-process-find' 'aux-window-screenshot' 'aux-menu-click' 'aux-window-list'
      'aux-window-focus' 'aux-window-post' 'aux-mouse-click' 'aux-dialog-list'
      'aux-dialog-accept'
    ] $on_windows)
    (tool-row 'netstat' (resolved-path { win-exe 'netstat.exe' }) [
      'aux-port-check' 'aux-wait-for-port'
    ] $on_windows)
    (tool-row 'taskkill' (resolved-path { win-exe 'taskkill.exe' }) [
      'aux-process-stop-name' 'aux-process-stop-tree'
    ] $on_windows)
    (tool-row 'magick' (external-path 'magick') [
      'aux-shot-diff'
    ] false)
  ]

  # Missing means "a core tool for this OS did not resolve". Optional tools are
  # visible as absent rows; `ready` also requires the Nushell version floor.
  let missing = ($tools | where { |t| $t.core and (not $t.found) } | get name)
  let known = ($hints | columns)
  let install_hints = ($tools
    | where { |t| (not $t.found) and ($t.name in $known) }
    | reduce --fold {} { |t, acc| $acc | upsert $t.name ($hints | get $t.name) })

  let current_version = ((version).version)
  let meets_min = ((aux-semver-compare $current_version $min_nu_version) >= 0)

  {
    ready: (($missing | is-empty) and $meets_min)
    tools: $tools
    missing: $missing
    install_hints: $install_hints
    nushell: {
      version: $current_version
      minimum: $min_nu_version
      meets_min: $meets_min
    }
  }
}
