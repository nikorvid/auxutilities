# File search: regex grep with line numbers, and exact-line excerpts for edits.

use internal.nu [open-text prune-dirs]

# Compile the pattern once, so a bad regex names itself instead of surfacing as
# Nushell's generic "Invalid value" from inside a pipeline.
def compile [pattern: string, ignore_case: bool] {
  let pat = (if $ignore_case { '(?i)' + $pattern } else { $pattern })
  try { '' =~ $pat } catch {
    error make { msg: $"invalid regex: ($pattern)" }
  }
  $pat
}

# Files under a root, with the noise directories pruned and an optional
# extension allowlist.
#
# The walk is done relative to the root instead of interpolating the root into
# a glob pattern: wax cannot express a UNC path (`//server/share`) and reads
# `(x)` as grouping, so a root like `C:\Program Files (x86)` or
# `\\server\share` would otherwise match nothing.
def search-files [root: string, exts: list<string>, --all] {
  let abs = ($root | path expand)
  let exclude = (if $all { [] } else { (prune-dirs) })
  let files = (
    do {
      cd $abs
      glob '**/*' --exclude $exclude
    }
    | each { |p| $abs | path join $p }
    | where { |p| ($p | path type) == 'file' }
  )

  if ($exts | is-empty) {
    $files
  } else {
    let wanted = ($exts | each { |e| $e | str lowercase })
    $files | where { |p|
      let ext = (($p | path parse).extension | default '')
      ($ext | str lowercase) in $wanted
    }
  }
}

# Split text into lines, treating a lone CR (classic Mac) as a line break too.
# `lines` only knows LF and CRLF, which would otherwise report such a file as
# one line and mis-number every match after the first.
def split-lines [text: string] {
  $text
  | str replace --all ((char cr) + (char nl)) (char nl)
  | str replace --all (char cr) (char nl)
  | lines
}

# Regex-match one file, returning {file, line, text} records.
def scan-file [path: string, pattern: string, max_bytes: int] {
  if $max_bytes > 0 {
    let size = (ls $path | get 0.size | into int)
    if $size > $max_bytes { return [] }
  }

  let text = (open-text $path)
  if $text == null { return [] }

  split-lines $text
  | enumerate
  | where { |row| $row.item =~ $pattern }
  | each { |row|
      {file: $path, line: ($row.index + 1), text: ($row.item | str trim)}
    }
}

def grep-in [pattern: string, root: string, exts: list<string>, ignore_case: bool, max_bytes: int, all: bool] {
  if not ($root | path exists) {
    error make { msg: $"no such path: ($root)" }
  }
  let pat = (compile $pattern $ignore_case)
  let files = (if ($root | path type) == 'file' {
      [$root]
    } else {
      search-files $root $exts --all=$all
    })

  $files
  | par-each --keep-order { |f|
      # One file the OS will not hand over (a build lock, an AV scan) must not
      # void a whole-tree search; report it and keep going.
      try {
        scan-file $f $pat $max_bytes
      } catch { |err|
        print -e $"aux-grep: skipped ($f): ($err.msg)"
        []
      }
    }
  | flatten
}

# Regex-search files and return {file, line, text} records.
# Line numbers are 1-based, so they feed straight into aux-file-excerpt and
# an edit. `path` defaults to the current directory; a single file works too.
# Binary files are skipped silently; UTF-8 and BOM-marked UTF-16 text is
# decoded. `--max-kb 0` means no size limit.
#
# # Example
# > aux-grep 'fn main' src --ext [d]
# > aux-grep 'TODO' --ignore-case
export def aux-grep [
  pattern: string
  path?: string
  --ext: list<string> = []
  --ignore-case
  --max-kb: int = 2048
  --all          # do not prune .git/node_modules/target/...
] {
  let root = ($path | default $env.PWD)
  grep-in $pattern $root $ext $ignore_case ($max_kb * 1024) $all
}

# How many lines match, without returning the records.
#
# # Example
# > aux-grep-count 'unwrap\(' src --ext [rs]
export def aux-grep-count [
  pattern: string
  path?: string
  --ext: list<string> = []
  --ignore-case
  --max-kb: int = 2048
  --all
] {
  let root = ($path | default $env.PWD)
  (grep-in $pattern $root $ext $ignore_case ($max_kb * 1024) $all | length)
}

# Lines around an anchor, as {line, text} records.
#
# Text is returned **untrimmed**, so leading indentation survives and the line
# can be copied into an edit. Lines are split on LF, CRLF, or a lone CR (the
# trailing CR of a CRLF pair is dropped); a UTF-8 BOM is stripped from line 1.
# Anchor on a 1-based --line or the first line matching --pattern, and widen
# with --context.
#
# # Example
# > aux-file-excerpt src/main.d --pattern 'fn main' --context 3
export def aux-file-excerpt [
  path: string
  --line: int
  --pattern: string
  --context: int = 2
] {
  if not ($path | path exists) {
    error make { msg: $"no such file: ($path)" }
  }
  if $context < 0 {
    error make { msg: $"--context must be >= 0, got ($context)" }
  }

  let text = (open-text $path)
  if $text == null {
    error make { msg: $"not a text file: ($path)" }
  }
  let rows = (split-lines $text)
  let total = ($rows | length)

  let anchor = (if $line != null {
      $line
    } else if $pattern != null {
      let pat = (compile $pattern false)
      let hits = ($rows | enumerate | where { |r| $r.item =~ $pat })
      if ($hits | is-empty) {
        error make { msg: $"no line in ($path) matches ($pattern)" }
      }
      $hits.0.index + 1
    } else {
      error make { msg: 'pass --line or --pattern' }
    })

  if $anchor < 1 or $anchor > $total {
    error make { msg: $"line ($anchor) is outside 1..($total) of ($path)" }
  }

  let lo = ([1 ($anchor - $context)] | math max)
  let hi = ([$total ($anchor + $context)] | math min)

  $rows
  | enumerate
  | skip ($lo - 1)
  | first ($hi - $lo + 1)
  | each { |r| {line: ($r.index + 1), text: $r.item} }
}
