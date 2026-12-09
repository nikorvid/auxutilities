# Log parsing for engine output (Godot/Unity) and the D toolchain (DMD/DUB).

use internal.nu [open-text]

const level_pattern = '(?i)^\s*(?<level>SCRIPT ERROR|ERROR|WARNING|INFO|CRITICAL)\s*:\s*(?<message>.*)$'

# DMD emits `source\app.d(12,5): Error: undefined identifier foo`.
const d_pattern = '(?i)^\s*(?<file>[^\s(]+)\((?<ln>\d+)(?:,\s*(?<col>\d+))?\)\s*:\s*(?<level>Error|Warning|Deprecation|Note)\s*:\s*(?<message>.*)$'

const dialects = ['engine' 'd' 'auto']

# A line that belongs to the diagnostic above it: indented, a `|` gutter, or a
# template instantiation trace.
def is-continuation [raw: string] {
  if ($raw | str length) == 0 { return false }
  let first = ($raw | str substring 0..0)
  ($first =~ '\s') or ($raw | str starts-with '|') or ($raw | str contains 'instantiated from here')
}

# Engine logs: level-prefixed lines, with `at:` continuations folded upward.
def parse-engine-text [source: string] {
  $source
  | lines
  | enumerate
  | reduce --fold [] { |row, acc|
      let text = ($row.item | str trim)
      if ($text | is-empty) {
        $acc
      } else {
        let parsed = ($row.item | parse --regex $level_pattern)
        if ($parsed | is-empty) {
          if (($text | str starts-with 'at:') and not ($acc | is-empty)) {
            let last = (($acc | length) - 1)
            $acc | upsert $last { |r|
              $r | update message $"($r.message) ($text)"
            }
          } else {
            $acc
          }
        } else {
          let hit = ($parsed | get 0)
          $acc ++ [{
            level: ($hit.level | str lowercase)
            message: ($hit.message | str trim)
            line: ($row.index + 1)
            log_line: ($row.index + 1)
            file: null
            column: null
          }]
        }
      }
    }
}

# D toolchain: file(line,col) positions, plus DUB's own bare `Error:` lines.
# Multi-line diagnostics (carets, `instantiated from here`) fold into the
# record above them, the same way `at:` does for engine logs.
def parse-d-text [source: string] {
  $source
  | lines
  | enumerate
  | reduce --fold [] { |row, acc|
      let text = ($row.item | str trim)
      if ($text | is-empty) {
        $acc
      } else {
        let direct = ($row.item | parse --regex $d_pattern)
        if not ($direct | is-empty) {
          let hit = ($direct | get 0)
          $acc ++ [{
            level: ($hit.level | str lowercase)
            message: ($hit.message | str trim)
            line: ($hit.ln | into int)
            log_line: ($row.index + 1)
            file: $hit.file
            column: (if $hit.col == null { null } else { $hit.col | into int })
          }]
        } else {
          let fallback = ($row.item | parse --regex $level_pattern)
          if not ($fallback | is-empty) {
            let hit = ($fallback | get 0)
            $acc ++ [{
              level: ($hit.level | str lowercase)
              message: ($hit.message | str trim)
              line: ($row.index + 1)
              log_line: ($row.index + 1)
              file: null
              column: null
            }]
          } else if (not ($acc | is-empty)) and (is-continuation $row.item) {
            let last = (($acc | length) - 1)
            $acc | upsert $last { |r| $r | update message $"($r.message) ($text)" }
          } else {
            $acc
          }
        }
      }
    }
}

def parse-log [source: string, dialect: string] {
  if $dialect == 'd' {
    parse-d-text $source
  } else if $dialect == 'auto' {
    # Whichever grammar finds more wins; a dub log has one bare `Error:` that
    # the engine grammar would latch onto, and more positioned DMD lines.
    let engine = (parse-engine-text $source)
    let d = (parse-d-text $source)
    if ($d | length) > ($engine | length) { $d } else { $engine }
  } else {
    parse-engine-text $source
  }
}

# Read the log from a path, or from the pipeline. A UTF-8 BOM is stripped
# either way, otherwise it sits in front of the first line and no level pattern
# matches.
def read-source [path: any, piped: string] {
  let text = (if $path != null {
      let from_file = (open-text $path)
      if $from_file == null {
        error make { msg: $"not a text file: ($path)" }
      }
      $from_file
    } else {
      $piped
    })
  $text | str replace --regex '^\u{FEFF}' ''
}

# Parse a log into `{level, message, line, log_line, file, column}` records.
#
# Pass a file path, or pipe raw text in. Levels come back lowercase, so
# `error` also matches `script error`. `line` is the source line when the
# format carries one (DMD does), otherwise the line in the log; `log_line` is
# always the position in the log.
#
# --dialect picks the grammar:
#   engine — Godot/Unity `ERROR: ...` lines (default)
#   d      — DMD `file(line,col): Error: ...` plus DUB's bare `Error:` lines
#   auto   — whichever of the two grammars matches more lines
#
# # Example
# > dub build o+e>| aux-log-parse --dialect auto
export def aux-log-parse [path?: string, --dialect: string = 'engine'] {
  # `$in` is bound to the previous expression in this block, so read it before
  # any other statement runs.
  let piped = ($in | default "")
  if not ($dialect in $dialects) {
    error make { msg: $"unknown dialect ($dialect); use engine, d or auto" }
  }
  parse-log (read-source $path $piped) $dialect
}

# Only the error-level records from a log.
#
# # Example
# > dub build o+e>| aux-log-errors --dialect d
export def aux-log-errors [path?: string, --dialect: string = 'engine'] {
  let piped = ($in | default "")
  if not ($dialect in $dialects) {
    error make { msg: $"unknown dialect ($dialect); use engine, d or auto" }
  }
  parse-log (read-source $path $piped) $dialect | where { |r| $r.level =~ 'error' }
}
