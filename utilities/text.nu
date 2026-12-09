# File and text transforms.

use internal.nu [open-text copy-verified]

# Normalize line endings in place to `lf` or `crlf`.
#
# Handles CRLF, lone CR and LF, so a classic-Mac file is fixed too. Returns
# `{path, ending, changed}` with `path` expanded to an absolute path — no write
# happens when the file is already right. The rewrite stages a sibling temp and
# swaps it in, then verifies the byte count, so a failed write cannot leave a
# half-written file. `--dry-run` returns `{path, would_change}` and writes
# nothing.
#
# The rewrite is in place with no backup; call aux-file-backup first if you
# need one.
#
# # Example
# > aux-file-normalize src/main.d lf
# > aux-file-normalize src/main.d crlf --dry-run
export def aux-file-normalize [path: string, ending: string = "lf", --dry-run] {
  if $ending not-in ['lf' 'crlf'] {
    error make { msg: $"unknown ending ($ending); use lf or crlf" }
  }

  let target = ($path | path expand)

  # Saving writes UTF-8, so normalising a UTF-16 file would silently transcode
  # it (and drop its BOM). Refuse instead; converting encodings is not this
  # command's job. A BOM-less UTF-16 file arrives as a string with NULs, so the
  # byte-stream check alone is not enough.
  let probe = (open --raw $target)
  if ($probe | describe) != 'string' {
    let head = (try { $probe | bytes at 0..1 } catch { 0x[] })
    let kind = (if ($head == 0x[FFFE]) or ($head == 0x[FEFF]) { 'UTF-16' } else { 'non-UTF-8' })
    error make { msg: $"refusing to rewrite a ($kind) file: ($target); convert it to UTF-8 first" }
  }
  if ($probe | str contains "\u{0000}") {
    error make { msg: $"refusing to transcode UTF-16 file: ($target); convert it to UTF-8 first" }
  }

  # A UTF-8 BOM is load-bearing for `.ps1` (PowerShell 5.1 reads a BOM-less
  # script as ANSI), so preserve it across the rewrite.
  let had_bom = ($probe | str starts-with "\u{FEFF}")
  let raw = ($probe | str replace --regex '^\u{FEFF}' '')

  let unified = ($raw | str replace --all --regex '\r\n|\r' "\n")
  let normalized = (if $ending == "crlf" {
      $unified | str replace --all "\n" "\r\n"
    } else {
      $unified
    })
  let payload = (if $had_bom { "\u{FEFF}" + $normalized } else { $normalized })

  let changed = ($payload != $probe)

  if $dry_run {
    return {path: $target, would_change: $changed}
  }

  if $changed {
    # Stage beside the target and swap, the same discipline as copy-verified:
    # `save --force` truncates the real file if the write fails midway.
    let staged = $"($target).tmp"
    let aside = $"($target).old"
    $payload | save --raw --force $staged
    if not ($staged | path exists) {
      error make { msg: $"could not write ($staged)" }
    }

    rm -f $aside
    mv $target $aside
    mv $staged $target
    if not ($target | path exists) {
      error make { msg: $"normalize did not land: ($target) (staged at ($staged), previous at ($aside))" }
    }
    rm -f $aside

    let wanted = ($payload | encode utf-8 | bytes length)
    let landed = ((ls $target | get 0.size) | into int)
    if $landed != $wanted {
      error make { msg: $"normalize truncated: ($target) is ($landed) bytes, expected ($wanted)" }
    }
  }
  {path: $target, ending: $ending, changed: $changed}
}

# Collapse runs of whitespace to one space and trim the ends.
#
# # Example
# > aux-text-squeeze "  a   b \n c "
# a b c
export def aux-text-squeeze [text: string] {
  ($text | str replace --all --regex '\s+' ' ' | str trim)
}

# Bytes of prefix used to decide whether a file is text.
const probe_bytes = 4096

# A lazy line source for a text file.
#
# A UTF-16 or BOM-prefixed file is decoded first (a UTF-8 BOM does not survive
# the byte-stream decoder, and UTF-16 cannot be split on LF at all); anything
# else streams straight off disk. Deciding which never reads the whole file.
def text-source [path: string] {
  let head = (open --raw $path | bytes at 0..($probe_bytes - 1))
  let n = ($head | bytes length)

  let bom16 = (if $n >= 2 { ($head | bytes at 0..1) in [0x[FFFE] 0x[FEFF]] } else { false })
  let bom8 = (if $n >= 3 { ($head | bytes at 0..2) == 0x[EFBBBF] } else { false })

  if $bom16 or $bom8 {
    let text = (open-text $path)
    if $text == null {
      error make { msg: $"not a text file: ($path)" }
    }
    return { $text | lines }
  }

  # `decode utf-8` is lossy: bad bytes become U+FFFD and no longer round-trip,
  # which is what "binary" means here. The last 16 bytes are dropped so a
  # prefix ending mid-sequence is not mistaken for corruption.
  if $n > 0 {
    let probe = (if $n > 16 { $head | bytes at 0..($n - 17) } else { $head })
    if (($probe | decode utf-8 | encode utf-8) != $probe) {
      error make { msg: $"not a text file: ($path)" }
    }
  }
  { open --raw $path | lines }
}

# Non-empty, trimmed lines from a text file. A UTF-8 BOM is stripped.
#
# The file is streamed, so a large log does not have to fit in memory;
# `--max-kb` (default 2048, `0` = no limit) is the guard against pointing it at
# something enormous by accident.
#
# # Example
# > aux-text-lines logs/build.txt | first 2
# ["Starting build" "OK"]
export def aux-text-lines [path: string, --max-kb: int = 2048] {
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

  do (text-source $path)
  | each { |line| $line | str trim }
  | where { |line| not ($line | is-empty) }
}

# Copy a file to `<path>.bak`, refusing to destroy an existing backup.
#
# Returns `{source, backup, bytes}` with absolute paths. Pass --force to
# overwrite a previous backup. `--dry-run` returns
# `{source, backup, overwrites, bytes}` and writes nothing, so it never needs
# --force.
#
# # Example
# > aux-file-backup src/main.d
# > aux-file-backup src/main.d --dry-run
export def aux-file-backup [path: string, --force, --dry-run] {
  let source = ($path | path expand)
  if not ($source | path exists) {
    error make { msg: $"no such file: ($source)" }
  }
  if ($source | path type) != 'file' {
    error make { msg: $"not a file: ($source)" }
  }

  let backup = $"($source).bak"
  let overwrites = ($backup | path exists)
  let bytes = ((ls $source | get 0.size) | into int)

  if $dry_run {
    return {source: $source, backup: $backup, overwrites: $overwrites, bytes: $bytes}
  }

  if $overwrites {
    if not $force {
      error make { msg: $"backup already exists: ($backup); pass --force to overwrite" }
    }
    if ($backup | path type) != 'file' {
      error make { msg: $"($backup) exists and is not a file" }
    }
  }

  # `cp` returns quietly when the destination refuses the write, and removing a
  # hard-linked `.bak` first would then leave no backup at all. copy-verified
  # stages the bytes, swaps them in, and checks the result.
  let landed = (copy-verified $source $backup)
  {source: $source, backup: $backup, bytes: $landed}
}
