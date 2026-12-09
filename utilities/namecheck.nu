# Check that the `aux-` names used by files really exist in the catalogue.
#
# This is the guard the docs and examples needed by hand: a renamed command, or
# a name that only ever existed in a comment, used to survive every check until
# a reader tried to run it.
#
# Scan rule (one rule, so it is easy to predict):
# - Comment lines are skipped everywhere: a line whose trimmed form starts with
#   `#`.
# - A `.md` file is scanned only inside fenced Nushell blocks (`nu`, `nushell`,
#   or a `nu ...` info string). Prose, headings and other fences (`sh`,
#   `powershell`, ...) are ignored, because they are not Nushell code.
# - Every other file is scanned line by line, comments excluded.
#
# Names are matched as whole tokens, `\baux-[a-z0-9-]+\b`, so `aux-grep` is not
# satisfied by `aux-grep-count` and a prefix such as `myaux-grep` is not a hit.
# Each file reports a name once, at its first line.

use catalog.nu [aux-catalog]
use internal.nu [fence-language open-text]

# Keep only the lines inside ```nu fences, with their original 1-based numbers.
def markdown-nu-lines [rows: list<record>] {
  mut in_nu = false
  mut kept = []
  for row in $rows {
    let trimmed = ($row.text | str trim)
    if ($trimmed | str starts-with '```') {
      if $in_nu {
        $in_nu = false
      } else if ((fence-language $trimmed) == 'nu') {
        $in_nu = true
      }
      continue
    }
    if $in_nu {
      $kept = ($kept | append $row)
    }
  }
  $kept
}

# `aux-` tokens in one line, deduped per file by the caller.
def tokens [text: string] {
  $text | parse --regex '(?<name>\baux-[a-z0-9-]+\b)' | get name
}

# Check every `aux-` name used by `files` against the command catalogue.
#
# Returns `{checked, files, unknown}`: `checked` is the number of distinct
# `(file, name)` references scanned (a name repeated in one file counts once),
# `files` is the number of input files, and `unknown` lists
# `{file, line, name}` records in file and line order.
#
# A missing or unreadable input file raises and names it. An empty file list
# returns zero counts rather than raising.
#
# `--fail` raises after scanning when anything is unknown, with the locations
# in the message; without it the caller decides what to do with `unknown`.
#
# # Parameters
# - `files`: paths to scan; each must exist and be readable text
# - `--fail`: raise when any name is unknown
#
# # Example
# > aux-name-check [examples/run-all.nu]
# ╭─────────┬───────╮
# │ checked │ 12    │
# │ files   │ 1     │
# │ unknown │ ╭───╮ │
# │         │ │ [] │ │
# │         │ ╰───╯ │
# ╰─────────┴───────╯
export def aux-name-check [
  files: list<string> # files to scan
  --fail              # raise when any name is unknown
] {
  if ($files | is-empty) {
    return {checked: 0, files: 0, unknown: []}
  }

  let known = (aux-catalog | get command | uniq)

  let found = ($files | each { |file|
      if not ($file | path exists) {
        error make { msg: $"aux-name-check: file not found: ($file)" }
      }

      let text = (open-text $file)
      if $text == null {
        error make { msg: $"aux-name-check: not readable text: ($file)" }
      }

      let extension = (($file | path parse).extension? | default '' | str lowercase)
      let rows = ($text | lines | enumerate | each { |row|
          {line: ($row.index + 1), text: $row.item}
        })

      let scoped = (if $extension == 'md' { markdown-nu-lines $rows } else { $rows })

      $scoped
      | where { |row| not (($row.text | str trim) | str starts-with '#') }
      | each { |row|
          tokens $row.text | each { |name| {file: $file, line: $row.line, name: $name} }
        }
      | flatten
      # Rows arrive in line order, so the first occurrence of a name wins.
      | uniq-by name
    }
    | flatten)

  let unknown = ($found | where { |hit| $hit.name not-in $known })

  if $fail and not ($unknown | is-empty) {
    let listed = ($unknown | each { |hit| $"($hit.name) at ($hit.file):($hit.line)" } | str join '; ')
    error make { msg: $"aux-name-check: ($unknown | length) unknown names: ($listed)" }
  }

  {checked: ($found | length), files: ($files | length), unknown: $unknown}
}
