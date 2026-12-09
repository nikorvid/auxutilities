# TEMPLATE — copy this file to `utilities/<group>.nu` and adapt it.
#
# A module is a *group* of related commands, not one command per file. Name the
# file for the group (`search.nu`, `win32.nu`, `port.nu`) and name the commands
# for what they do. Keep this module comment at the top and private helpers
# unprefixed.
#
# After copying, follow templates/WALKTHROUGH.md in order:
#   module -> register in utilities/mod.nu -> INDEX row -> test -> run tests
#
# Group: human-readable byte sizes.

# Round a float to two decimals for display.
#
# Private: no `export`, so it stays inside this module and never enters a
# `use ... *` glob.
def two-decimals [value: float] {
  $value | math round --precision 2
}

# Format a byte count as a compact human-readable string.
#
# # Parameters
# - `bytes`: non-negative size in bytes
# - `--binary`: use 1024-based units (KiB/MiB) instead of 1000-based (kB/MB)
#
# # Example
# > aux-format-bytes 1536
# 1.54 kB
# > aux-format-bytes 1536 --binary
# 1.5 KiB
export def aux-format-bytes [
  bytes: int               # non-negative size in bytes
  --binary                 # 1024-based units instead of 1000-based
] {
  if $bytes < 0 {
    error make { msg: $"bytes must be >= 0, got ($bytes)" }
  }

  let base = (if $binary { 1024 } else { 1000 })
  let units = (if $binary {
      ['B' 'KiB' 'MiB' 'GiB' 'TiB']
    } else {
      ['B' 'kB' 'MB' 'GB' 'TB']
    })

  mut value = ($bytes | into float)
  mut index = 0
  while $value >= $base and $index < (($units | length) - 1) {
    $value = ($value / $base)
    $index += 1
  }

  if $index == 0 {
    $"($bytes) B"
  } else {
    $"((two-decimals $value)) ($units | get $index)"
  }
}

# Parse a string such as "1.5 MB" back into a byte count.
#
# # Parameters
# - `text`: size with a B/kB/MB/GB/TB suffix; case and spaces are ignored
#
# # Example
# > aux-parse-size "1.5 MB"
# 1500000
export def aux-parse-size [text: string] {
  let cleaned = ($text | str trim | str uppercase | str replace --all ' ' '')
  if not ($cleaned =~ '^\d+(\.\d+)?(B|KB|MB|GB|TB)$') {
    error make { msg: $"unrecognised size: ($text)" }
  }

  let value = ($cleaned | str replace --regex '^(\d+(?:\.\d+)?).*$' '$1' | into float)
  let suffix = ($cleaned | str replace --regex '^[\d.]+' '')
  let units = {
    B: 1
    KB: 1000
    MB: 1000000
    GB: 1000000000
    TB: 1000000000000
  }

  (($value * ($units | get $suffix)) | math round | into int)
}
