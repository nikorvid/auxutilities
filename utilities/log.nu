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

# Bytes of prefix used to classify a file. Deciding a file is text used to mean
# reading all of it; a prefix answers the same question for a log-sized file.
const probe_bytes = 4096

# Classify a log from a bounded prefix.
#
# `stream` — plain UTF-8 text, feed it through `open --raw | lines`.
# `bound`  — decoded here, because a UTF-16 or BOM-prefixed file cannot go
#            through the byte-stream decoder (a UTF-8 BOM comes back as
#            replacement characters, which would hide an error on line 1).
# `binary` — not text; the caller raises.
def probe-text [path: string] {
  let head = (open --raw $path | bytes at 0..($probe_bytes - 1))
  let n = ($head | bytes length)
  if $n == 0 { return {kind: 'stream'} }

  if $n >= 2 {
    let bom2 = ($head | bytes at 0..1)
    if ($bom2 == 0x[FFFE]) or ($bom2 == 0x[FEFF]) {
      let text = (open-text $path)
      return (if $text == null { {kind: 'binary'} } else { {kind: 'bound', text: $text} })
    }
  }

  let has_bom = (if $n >= 3 { ($head | bytes at 0..2) == 0x[EFBBBF] } else { false })
  if $has_bom {
    let text = (open-text $path)
    return (if $text == null { {kind: 'binary'} } else { {kind: 'bound', text: $text} })
  }

  # `decode utf-8` is lossy: bad bytes become U+FFFD and no longer round-trip,
  # which is what "binary" means here. Drop the last 16 bytes so a prefix that
  # ends mid-sequence is not mistaken for corruption.
  let m = ($head | bytes length)
  if $m > 0 {
    let probe = (if $m > 16 { $head | bytes at 0..($m - 17) } else { $head })
    if (($probe | decode utf-8 | encode utf-8) != $probe) { return {kind: 'binary'} }
  }
  {kind: 'stream'}
}

# A lazy line source for a log path. `do` on a closure keeps the pipeline
# streaming: the parsed log is a read, not six times its size in RAM.
def path-source [path: string] {
  let probe = (probe-text $path)
  if $probe.kind == 'binary' {
    error make { msg: $"not a text file: ($path)" }
  }
  if $probe.kind == 'bound' {
    { $probe.text | lines }
  } else {
    { open --raw $path | lines }
  }
}

# A lazy line source for piped text. A BOM is stripped only when there is one;
# `str replace` on every input copied the whole log just to look at byte 0.
def piped-source [text: string] {
  # `str substring` mangles a leading BOM in this Nushell (it yields replacement
  # characters), so drop it with the same regex the old code used — but only
  # when one is actually there, instead of copying every input.
  let clean = (if ($text | str starts-with "\u{FEFF}") {
      $text | str replace --regex '^\u{FEFF}' ''
    } else {
      $text
    })
  { $clean | lines }
}

# One engine line folded into the records so far. Continuations need the record
# above them, so this step is order-dependent and stays serial.
def engine-step [raw: string, index: int, acc: list] {
  let text = ($raw | str trim)
  if ($text | is-empty) { return $acc }

  let parsed = ($raw | parse --regex $level_pattern)
  if ($parsed | is-empty) {
    if (($text | str starts-with 'at:') and not ($acc | is-empty)) {
      let last = (($acc | length) - 1)
      return ($acc | upsert $last { |r| $r | update message $"($r.message) ($text)" })
    }
    return $acc
  }

  let hit = ($parsed | get 0)
  $acc ++ [{
    level: ($hit.level | str lowercase)
    message: ($hit.message | str trim)
    line: ($index + 1)
    log_line: ($index + 1)
    file: null
    column: null
  }]
}

# One D-toolchain line folded into the records so far.
def d-step [raw: string, index: int, acc: list] {
  let text = ($raw | str trim)
  if ($text | is-empty) { return $acc }

  let direct = ($raw | parse --regex $d_pattern)
  if not ($direct | is-empty) {
    let hit = ($direct | get 0)
    return ($acc ++ [{
      level: ($hit.level | str lowercase)
      message: ($hit.message | str trim)
      line: ($hit.ln | into int)
      log_line: ($index + 1)
      file: $hit.file
      column: (if $hit.col == null { null } else { $hit.col | into int })
    }])
  }

  let fallback = ($raw | parse --regex $level_pattern)
  if not ($fallback | is-empty) {
    let hit = ($fallback | get 0)
    return ($acc ++ [{
      level: ($hit.level | str lowercase)
      message: ($hit.message | str trim)
      line: ($index + 1)
      log_line: ($index + 1)
      file: null
      column: null
    }])
  }

  if (not ($acc | is-empty)) and (is-continuation $raw) {
    let last = (($acc | length) - 1)
    return ($acc | upsert $last { |r| $r | update message $"($r.message) ($text)" })
  }
  $acc
}

# Fold a line source into records, one chunk at a time.
#
# `$acc ++ [$x]` copies the whole accumulator, so folding a 300k-record log in
# one pass is O(n^2) — minutes, not seconds. Each chunk's records are appended
# to the output once instead, and the last record of a chunk is carried so a
# continuation line on a chunk boundary still lands on its own record. The
# per-line step is unchanged and remains serial.
def fold-lines [source: closure, step: closure] {
  let st = (do $source
    | chunks 1000
    | reduce --fold {out: [], pending: null, offset: 0} { |chunk, st|
        let seed = (if $st.pending == null { [] } else { [$st.pending] })
        let base = $st.offset
        let recs = ($chunk
          | enumerate
          | reduce --fold $seed { |row, acc| do $step $row.item ($base + $row.index) $acc })
        let n = ($recs | length)
        {
          out: ($st.out ++ (if $n <= 1 { [] } else { $recs | first ($n - 1) }))
          pending: (if $n == 0 { $st.pending } else { $recs | last })
          offset: ($base + ($chunk | length))
        }
      })

  if $st.pending == null { $st.out } else { $st.out ++ [$st.pending] }
}

# Engine logs: level-prefixed lines, with `at:` continuations folded upward.
def parse-engine-lines [source: closure] {
  fold-lines $source { |raw, index, acc| engine-step $raw $index $acc }
}

# D toolchain: file(line,col) positions, plus DUB's own bare `Error:` lines.
# Multi-line diagnostics (carets, `instantiated from here`) fold into the
# record above them, the same way `at:` does for engine logs.
def parse-d-lines [source: closure] {
  fold-lines $source { |raw, index, acc| d-step $raw $index $acc }
}

def parse-log [source: closure, dialect: string] {
  if $dialect == 'd' {
    parse-d-lines $source
  } else if $dialect == 'auto' {
    # Whichever grammar finds more wins; a dub log has one bare `Error:` that
    # the engine grammar would latch onto, and four positioned DMD lines.
    let engine = (parse-engine-lines $source)
    let d = (parse-d-lines $source)
    if ($d | length) > ($engine | length) { $d } else { $engine }
  } else {
    parse-engine-lines $source
  }
}

# Resolve `path`/piped text into a line source, with the size guard applied to
# the path form. Piped text is already in memory, so there is nothing to cap.
def make-source [path: any, piped: string, max_kb: int] {
  if $path == null { return (piped-source $piped) }

  if not ($path | path exists) {
    error make { msg: $"no such file: ($path)" }
  }
  if ($path | path type) != 'file' {
    error make { msg: $"not a file: ($path)" }
  }
  let size = (ls $path | get 0.size | into int)
  if $max_kb > 0 and $size > ($max_kb * 1024) {
    let kb = ($size / 1024 | math ceil)
    error make { msg: $"($path) is ($kb) KB, over --max-kb ($max_kb); pass --max-kb 0 to read it anyway" }
  }
  path-source $path
}

# Parse a log into `{level, message, line, log_line, file, column}` records.
#
# Pass a file path, or pipe raw text in. Levels come back lowercase, so
# `error` also matches `script error`. `line` is the source line when the
# format carries one (DMD does), otherwise the line in the log; `log_line` is
# always the position in the log.
#
# The file is streamed, never held whole; `--max-kb` (default 2048, `0` = no
# limit) guards against pointing it at something enormous by accident.
#
# --dialect picks the grammar:
#   engine — Godot/Unity `ERROR: ...` lines (default)
#   d      — DMD `file(line,col): Error: ...` plus DUB's bare `Error:` lines
#   auto   — whichever of the two grammars matches more lines
#
# # Example
# > dub build o+e>| aux-log-parse --dialect auto
export def aux-log-parse [
  path?: string
  --dialect: string = 'engine'
  --max-kb: int = 2048
] {
  # `$in` is bound to the previous expression in this block, so read it before
  # any other statement runs.
  let piped = ($in | default "")
  if not ($dialect in $dialects) {
    error make { msg: $"unknown dialect ($dialect); use engine, d or auto" }
  }
  parse-log (make-source $path $piped $max_kb) $dialect
}

# Only the error-level records from a log.
#
# `error`, `script error` and `critical` all count: a Godot log whose only
# diagnostic is `CRITICAL: ...` must not come back empty from an errors query.
#
# # Example
# > dub build o+e>| aux-log-errors --dialect d
export def aux-log-errors [
  path?: string
  --dialect: string = 'engine'
  --max-kb: int = 2048
] {
  let piped = ($in | default "")
  if not ($dialect in $dialects) {
    error make { msg: $"unknown dialect ($dialect); use engine, d or auto" }
  }
  parse-log (make-source $path $piped $max_kb) $dialect
  | where { |r| $r.level in ['error' 'script error' 'critical'] }
}
