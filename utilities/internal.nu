# Internal helpers shared by other modules. Not exported from mod.nu.

const nul = "\u{0000}"

# Directories that never hold the source or assets an agent is looking for.
export def prune-dirs [] {
  [
    '**/.git/**'
    '**/node_modules/**'
    '**/target/**'
    '**/obj/**'
    '**/bin/**'
    '**/.venv/**'
    '**/__pycache__/**'
  ]
}

# Absolute path to Windows PowerShell.
#
# `CreateProcess` searches the current directory before PATH, so a
# `powershell.exe` planted in a repo the agent just `cd`ed into would be run
# instead. Always resolve to System32, and fail loudly rather than silently
# falling back to a name that PATH would resolve.
export def ps-exe [] {
  let root = ($env.SystemRoot | default 'C:\Windows')
  let win = ($root | path join 'System32' 'WindowsPowerShell' 'v1.0' 'powershell.exe')
  if ($win | path exists) { return $win }

  let pwsh = (which pwsh | where { |row| not ($row.path | is-empty) })
  if not ($pwsh | is-empty) { return ($pwsh | get 0.path) }

  error make { msg: $"powershell not found at ($win), and no pwsh on PATH" }
}

# Absolute path to a System32 tool (`taskkill.exe`, `netstat.exe`).
export def win-exe [name: string] {
  let root = ($env.SystemRoot | default 'C:\Windows')
  let candidate = ($root | path join 'System32' $name)
  if ($candidate | path exists) { return $candidate }
  error make { msg: $"($name) not found at ($candidate)" }
}

# Parse `netstat -ano` stdout into `{proto, local, foreign, pid}` rows.
#
# Parsed positionally — proto, local, foreign, and pid-is-always-last — so a
# localised or multi-word state column cannot break (or crash) the parse.
#
# An empty table raises instead of returning `[]`. A real Windows netstat always
# lists sockets, so zero rows means the tool or the parse is broken, and
# returning nothing would make every port look free — a failure reported as a
# benign result. This lives here rather than in port.nu so the guard can be
# tested without faking a binary: `aux-` exports may not appear outside the
# catalogue, and internal.nu is the unregistered home for shared helpers.
export def parse-socket-table [stdout: string, source: string = 'netstat'] {
  let rows = (
    $stdout
    | lines
    | each { |line| $line | str trim }
    | where { |line| not ($line | is-empty) }
    | each { |line|
        let f = ($line | split row -r '\s+')
        if ($f | length) < 4 {
          null
        } else {
          let proto = ($f.0 | str uppercase)
          let pid = ($f | last)
          # `into int` on anything but digits is a hard error, so reject the row
          # rather than crash the whole table on an unexpected line.
          if ($proto not-in ['TCP' 'UDP']) or ($pid !~ '^\d+$') {
            null
          } else {
            {
              proto: $proto
              local: $f.1
              foreign: $f.2
              pid: ($pid | into int)
            }
          }
        }
      }
    | compact
  )

  if ($rows | is-empty) {
    error make {
      msg: $"($source) returned no TCP/UDP rows: it exited 0 with no parseable sockets; refusing to report ports as free"
    }
  }
  $rows
}

# The pixel count from `magick compare -metric AE` stderr, or null.
#
# ImageMagick 7 prints two numbers — `0 (0)` — where the second is the
# normalised error; ImageMagick 6 prints only the count. The count is the first
# token either way, and anything that is not an integer means the comparison
# produced no metric (an unreadable image, an unsupported format). Shared so the
# parser can be tested without ImageMagick installed.
export def parse-magick-ae [stderr: string] {
  let tokens = (($stderr | str trim) | split row -r '\s+')
  if ($tokens | is-empty) { return null }
  try { $tokens.0 | into int } catch { null }
}

# Escape wax glob metacharacters in a literal path, so a directory named
# `[x]` or `Program Files (x86)` is searched instead of being read as a
# character class or a group.
export def escape-glob [path: string] {
  $path
  | split chars
  | each { |ch| if ($ch in ['[' ']' '{' '}' '*' '?' '(' ')']) { '\' + $ch } else { $ch } }
  | str join
}

# Normalise a path for use as a glob root: expand, forward slashes, no
# trailing slash, metacharacters escaped.
export def glob-root [path: string] {
  let expanded = ($path | path expand | str replace --all '\' '/')
  let trimmed = ($expanded | str replace --regex '/+$' '')
  escape-glob ($trimmed | if ($trimmed | is-empty) { '/' } else { $in })
}

# The language of a Markdown opening fence, or null when the line does not open
# a Nushell block.
#
# Canonical across the checkers: `nu` and `nushell` are the same language, and
# an info string that starts with `nu` followed by whitespace (`nu title=...`)
# is still a Nushell sample. A different language such as `nu-whatever`, `sh`
# or `js` returns null. Both `aux-name-check` and `aux-doc-samples` call this,
# so a document cannot be scanned by one and ignored by the other.
export def fence-language [line: string] {
  let trimmed = ($line | str trim)
  if not ($trimmed | str starts-with '```') { return null }
  let info = ($trimmed | str substring 3.. | str trim)
  if ($info == 'nushell') or ($info =~ '^nu(\s|$)') { 'nu' } else { null }
}

# True when a string looks like UTF-16LE decoded as UTF-8: every character at
# an odd offset is NUL and every character at an even offset is ASCII.
def looks-like-utf16le [text: string] {
  let chars = ($text | split chars)
  if (($chars | length) <= 1) or ((($chars | length) mod 2) != 0) { return false }
  let indexed = ($chars | enumerate)
  let odd_ok = ($indexed | where { |r| ($r.index mod 2) == 1 } | all { |r| $r.item == $nul })
  let even_ok = ($indexed | where { |r| ($r.index mod 2) == 0 } | all { |r| $r.item < "\u{0080}" })
  $odd_ok and $even_ok
}

# Read a file as text, decoding UTF-16 when its BOM says so and stripping a
# UTF-8 BOM. Returns null for bytes that are not text in either encoding.
export def open-text [path: string] {
  let raw = (open --raw $path)

  if ($raw | describe) == 'string' {
    let stripped = ($raw | str replace --regex '^\u{FEFF}' '')

    # Cheap guard first: the per-character scan is only needed for the rare
    # NUL-bearing file, and splitting every source file into chars made this
    # ~750x slower than `open --raw | lines`.
    if not ($stripped | str contains $nul) { return $stripped }

    if (looks-like-utf16le $stripped) {
      return ($stripped | encode utf-8 | decode utf-16le)
    }
    return $stripped
  }

  let head = (try { $raw | bytes at 0..1 } catch { 0x[] })
  if ($head == 0x[FFFE]) or ($head == 0x[FEFF]) {
    if ((($raw | bytes length) mod 2) != 0) { return null }
    return ($raw | decode utf-16 | str replace --regex '^\u{FEFF}' '')
  }
  null
}

# Decode a file that is neither UTF-8 nor UTF-16 as CP1252, when it looks like
# legacy 8-bit text. Returns null for genuinely binary content.
#
# A NUL byte never occurs in text and does occur in almost every binary format,
# so it is the dividing line; control characters other than tab/LF/CR (and the
# C1 block CP1252 maps to itself) are everywhere in images and archives,
# including the ones that happen to contain no NUL.
#
# The caller announces the fallback: returning nothing for a file that was
# never read is indistinguishable from a real miss. Shared so aux-grep and
# aux-file-excerpt cannot drift on which legacy files they accept.
export def decode-legacy [path: string] {
  let raw = (open --raw $path)
  let text = (if ($raw | describe) == 'string' {
      $raw
    } else {
      try { $raw | decode cp1252 } catch { return null }
    })
  if ($text =~ '[\x00-\x08\x0B\x0C\x0E-\x1F\x7F-\x9F]') { return null }
  $text
}

# Copy a file, raising when the write does not land.
#
# `cp` returns without raising when the destination refuses the write (a
# read-only file, a locked target), so a caller that trusts it reports success
# for work that never happened — which is how a backup can be destroyed and a
# golden image left untouched while both commands claim success. Stage a temp
# beside the destination, then swap it in, then verify the byte count.
export def copy-verified [source: string, dest: string] {
  if ($dest | path exists) and ($dest | path type) != 'file' {
    error make { msg: $"($dest) exists and is not a file" }
  }

  let wanted = ((ls $source | get 0.size) | into int)
  let bytes = (open --raw $source)

  swap-verified $dest $wanted 'copy' { |staged| $bytes | save --raw --force $staged }
}

# Stage `dest` beside itself, swap it in, and verify the byte count.
#
# `write` receives the staging path and must create it; `wanted` is the byte
# count the finished file must have; `label` names the operation in errors.
# Returns the landed byte count. The old file is moved aside rather than
# deleted, so a failed swap leaves both copies recoverable.
#
# Shared by copy-verified (which stages source bytes) and aux-file-normalize
# (which stages a transformed string): the failure being guarded against is the
# same — a `save --force` that truncates or is refused — even though the source
# of the bytes differs.
export def swap-verified [dest: string, wanted: int, label: string, write: closure] {
  let staged = $"($dest).tmp"
  let aside = $"($dest).old"

  do $write $staged
  if not ($staged | path exists) {
    error make { msg: $"could not write ($staged)" }
  }

  # Move the old file aside rather than deleting it: if the swap fails, both
  # copies still exist and the caller can recover.
  if ($dest | path exists) {
    rm -f $aside
    mv $dest $aside
  }
  mv $staged $dest
  if not ($dest | path exists) {
    error make { msg: $"($label) did not land: ($dest) (staged at ($staged), previous at ($aside))" }
  }
  rm -f $aside

  let landed = ((ls $dest | get 0.size) | into int)
  if $landed != $wanted {
    error make { msg: $"($label) truncated: ($dest) is ($landed) bytes, expected ($wanted)" }
  }
  $landed
}
