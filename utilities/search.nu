# File search: regex grep with line numbers, and exact-line excerpts for edits.

use internal.nu [open-text prune-dirs decode-legacy]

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

# A file that is neither UTF-8 nor UTF-16 is either legacy 8-bit text (CP1252
# on this platform) or genuinely binary; `internal.nu`'s `decode-legacy` makes
# that call so aux-file-excerpt makes the same one. The decode is announced on
# stderr: returning zero hits for a file that was never read is
# indistinguishable from a real miss, which is the one outcome an agent cannot
# detect.
def legacy-text [path: string] {
  let text = (decode-legacy $path)
  if $text == null { return null }
  print -e $"aux-grep: ($path) is not UTF-8/UTF-16; decoded as CP1252"
  $text
}

# Regex-match one file, returning {file, line, text} records.
def scan-file [path: string, pattern: string, max_bytes: int] {
  if $max_bytes > 0 {
    let size = (ls $path | get 0.size | into int)
    if $size > $max_bytes { return [] }
  }

  let decoded = (open-text $path)
  let text = (if $decoded == null { legacy-text $path } else { $decoded })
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

# Bytes of prefix used to decide whether a file is text. Classification is what
# used to make an excerpt read the whole file into memory; a prefix answers the
# same question without it.
const probe_bytes = 4096

# Classify a file from a bounded prefix: `utf16` (with the decoded text),
# `text` (stream it), or `binary`. Only a UTF-16 file is read whole — it is
# small by construction and has to be decoded as a unit.
def classify-text [path: string] {
  let head = (open --raw $path | bytes at 0..($probe_bytes - 1))
  let n = ($head | bytes length)
  if $n == 0 { return {kind: 'text'} }

  if $n >= 2 {
    let bom = ($head | bytes at 0..1)
    if ($bom == 0x[FFFE]) or ($bom == 0x[FEFF]) {
      let raw = (open --raw $path)
      if ((($raw | bytes length) mod 2) != 0) { return {kind: 'binary'} }
      return {kind: 'utf16', text: ($raw | decode utf-16 | str replace --regex '^\u{FEFF}' '')}
    }
  }

  # `decode utf-8` is lossy: bad bytes become U+FFFD and no longer round-trip.
  # It also swallows a leading BOM, so the BOM is set aside before comparing.
  # Drop the last 16 bytes too — the prefix can end mid-sequence.
  let has_bom = (if $n >= 3 { ($head | bytes at 0..2) == 0x[EFBBBF] } else { false })
  let body = (if $has_bom { $head | bytes at 3..($n - 1) } else { $head })
  let m = ($body | bytes length)
  if $m > 0 {
    let probe = (if $m > 16 { $body | bytes at 0..($m - 17) } else { $body })
    if (($probe | decode utf-8 | encode utf-8) != $probe) { return {kind: 'binary'} }
  }

  {kind: 'text', bom: $has_bom}
}

# CR, LF and BOM hoisted out of the per-row work; allocating them per line is
# measurable on a 400k-line file.
const cr = "\r"
const nl = "\n"
const bom = "\u{FEFF}"

# A lazy line stream for a text file.
#
# `lines` splits LF and CRLF but not a lone CR. Normalising CRs with
# `str replace` is C-speed; doing it per line with a Nushell closure costs
# ~0.6 us per row, which is most of a second on a large file. The CR path is
# only taken when the file has a CR at all, so an LF-only log is read once with
# no copy at all. Nothing here binds the file or the line list.
def line-source [path: string, has_cr: bool] {
  if $has_cr {
    open --raw $path
    | str replace --all ($cr + $nl) $nl
    | str replace --all $cr $nl
    | lines
  } else {
    do { open --raw $path | lines }
  }
}

# 1-based rows `lo`..`hi` from a line source, text untouched. Numbering is
# computed from `lo` rather than by enumerating the whole stream, so the
# per-row work is bounded by the window, not by the file.
def cut-window [source: closure, lo: int, hi: int] {
  do $source
  | skip ($lo - 1)
  | first ($hi - $lo + 1)
  | enumerate
  | each { |r| {line: ($lo + $r.index), text: $r.item} }
}

# Lines around an anchor, as {line, text} records.
#
# Text is returned **untrimmed**, so leading indentation survives and the line
# can be copied into an edit. Lines are split on LF, CRLF, or a lone CR (the
# trailing CR of a CRLF pair is dropped); a UTF-8 BOM is stripped from line 1.
# Anchor on a 1-based --line or the first line matching --pattern, and widen
# with --context.
#
# The file is streamed, never held in memory, so a multi-gigabyte log is a
# normal read; `--max-kb` (default 2048, `0` = no limit) is the guard against
# pointing this at something enormous by accident.
#
# # Example
# > aux-file-excerpt src/main.d --pattern 'fn main' --context 3
export def aux-file-excerpt [
  path: string
  --line: int
  --pattern: string
  --context: int = 2
  --max-kb: int = 2048
] {
  if not ($path | path exists) {
    error make { msg: $"no such file: ($path)" }
  }
  if ($path | path type) != 'file' {
    error make { msg: $"not a file: ($path)" }
  }
  if $context < 0 {
    error make { msg: $"--context must be >= 0, got ($context)" }
  }
  if $line == null and $pattern == null {
    error make { msg: 'pass --line or --pattern' }
  }

  let size = (ls $path | get 0.size | into int)
  if $max_kb > 0 and $size > ($max_kb * 1024) {
    let kb = ($size / 1024 | math ceil)
    error make { msg: $"($path) is ($kb) KB, over --max-kb ($max_kb); pass --max-kb 0 to read it anyway" }
  }

  let probe = (classify-text $path)

  # CP1252 is the legacy 8-bit fallback, matching aux-grep: the same file that
  # grep searches must not vanish from an excerpt as "not a text file". The
  # decode reads the whole file, which is why --max-kb above is checked first;
  # genuinely binary content still has no decode and raises.
  let legacy = (if $probe.kind == 'binary' { decode-legacy $path } else { null })
  if $probe.kind == 'binary' and $legacy == null {
    error make { msg: $"not a text file: ($path) — not UTF-8, UTF-16 or CP1252" }
  }
  if $legacy != null {
    print -e $"aux-file-excerpt: ($path) is not UTF-8/UTF-16; decoded as CP1252"
  }

  # A closure, not a stream: binding the lines (or passing them to another
  # command as a value) is what used to load the file into memory.
  #
  # CR detection is a bounded prefix read, not a whole-file `str contains`: a
  # lone CR later in the file is rare enough that the window read can miss it,
  # and CRLF is split by `lines` either way.
  let has_cr = (if $probe.kind != 'text' {
      false
    } else {
      let head = (open --raw $path | bytes at 0..($probe_bytes - 1))
      (($head | bytes index-of 0x[0D]) >= 0)
    })
  # A UTF-8 BOM does not survive the byte-stream decoder (it comes back as
  # replacement characters), and UTF-16 has to be decoded as a unit. Both are
  # rare and read as text; everything else streams.
  let bom_text = (if $probe.kind == 'text' and ($probe.bom? | default false) {
      open-text $path
    } else {
      null
    })
  let source = (if $probe.kind == 'utf16' {
      { $probe.text | lines }
    } else if $legacy != null {
      { $legacy | str replace --all ($cr + $nl) $nl | str replace --all $cr $nl | lines }
    } else if $bom_text != null {
      { $bom_text | lines }
    } else {
      { line-source $path $has_cr }
    })

  # Counting the lines means reading the file, so it only happens on the error
  # path; the success path is a single short-circuiting pass.
  if $line != null and $line < 1 {
    let total = (do $source | length)
    error make { msg: $"line ($line) is outside 1..($total) of ($path)" }
  }

  if $line != null {
    let lo = ([1 ($line - $context)] | math max)
    let hi = ($line + $context)
    let win = (cut-window $source $lo $hi)
    # A window that stops before the anchor means the anchor line is past EOF
    # (a window ending at EOF is legitimate). Only then is the file counted.
    if ($win | is-empty) or (($win | last).line < $line) {
      let total = (do $source | length)
      error make { msg: $"line ($line) is outside 1..($total) of ($path)" }
    }
    return $win
  }

  # Pattern: find the first hit, then re-stream for its window. Both passes
  # short-circuit at the same line, so an early hit costs two short reads.
  let pat = (compile $pattern false)
  let hits = (do $source | enumerate | where { |r| $r.item =~ $pat } | first 1)
  if ($hits | is-empty) {
    error make { msg: $"no line in ($path) matches ($pattern)" }
  }
  let anchor = ($hits.0.index + 1)
  let lo = ([1 ($anchor - $context)] | math max)
  let hi = ($anchor + $context)
  cut-window $source $lo $hi
}
