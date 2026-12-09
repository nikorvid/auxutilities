# Discover utilities from INDEX.md without hardcoding command names.

use internal.nu [open-text]

const index_md = (path self | path dirname | path join '..' 'INDEX.md')

# Parse the command table into records.
export def aux-catalog [] {
  let text = (open-text $index_md)
  if $text == null {
    error make { msg: $"INDEX.md is not readable text: ($index_md)" }
  }

  $text
  | lines
  | where { |line| $line | str starts-with '| `aux-' }
  | each { |line|
      # Do not trim cells before rejoining: a description may contain a literal
      # `|`, and trimming each fragment would eat the spaces around it.
      let cells = ($line | split row '|' | skip 1 | drop 1)
      {
        command: ($cells | get 0 | str trim | str replace --all '`' '')
        module: ($cells | get 1 | str trim | str replace --all '`' '')
        signature: ($cells | get 2 | str trim | str replace --all '`' '')
        # Rejoin everything after the signature, then unescape markdown's `\|`.
        description: ($cells | skip 3 | str join '|' | str trim | str replace --all '\|' '|')
      }
    }
}

# Search commands, descriptions, signatures and modules (case-insensitive).
#
# # Example
# > aux-find-command port
export def aux-find-command [pattern: string] {
  let needle = ($pattern | str lowercase)
  aux-catalog | where { |row|
    let haystack = ([$row.command $row.module $row.signature $row.description] | str join ' ' | str lowercase)
    $haystack | str contains $needle
  }
}
