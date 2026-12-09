# Nushell syntax checking, via the `nu --ide-check` machinery.

# Syntax-check Nushell files and return one record per diagnostic.
#
# Wraps `nu --ide-check <limit> <file>` so callers never have to discover the
# flag, know that its argument is a whole number, or parse the JSON lines it
# prints. Each record is `{file, severity, message, start, end}`, where
# `start`/`end` are the byte offsets `--ide-check` reports (`end` may equal
# `start` for a point diagnostic). An empty list means every file parsed clean.
#
# `--limit` is passed straight through: `--ide-check` stops after that many
# parse errors *per file*, so a badly broken file reports at most `--limit`
# diagnostics. Only `diagnostic` lines become records — `hint` lines (variable
# typing hints) are skipped, and the duplicate diagnostics `--ide-check` emits
# for a single parse error are collapsed.
#
# Diagnostics are data: they are returned, not raised. Pass `--fail` to raise a
# one-line summary when any diagnostic has `Error` severity, which is what a
# pre-commit hook or an agent's "did my edit break it?" step wants. nu's own
# exit status is not a signal here (it stays 0 when diagnostics exist), so a
# non-zero exit means nu could not read the file and raises naming the path.
#
# A missing path raises. A file whose extension is not `.nu` is still parsed as
# Nushell source (that is what `--ide-check` does), so it is accepted unless nu
# refuses to read it.
#
# # Example
# > aux-nu-check [utilities/search.nu]
# []
# > aux-nu-check [broken.nu] --fail
export def aux-nu-check [
  files: list<string>
  --limit: int = 100
  --fail
] : nothing -> list<record> {
  let exe = $nu.current-exe

  let rows = (
    $files
    | each { |file| check-file $exe $file $limit }
    | flatten
  )

  if $fail {
    let errors = ($rows | where severity == 'Error')
    if not ($errors | is-empty) {
      let first = ($errors | first)
      let n_err = ($errors | length)
      let n_files = ($errors | get file | uniq | length)
      let e_word = (if $n_err == 1 { 'error' } else { 'errors' })
      let f_word = (if $n_files == 1 { 'file' } else { 'files' })
      let first_msg = ($first.message | lines | first | str trim)
      error make {
        msg: ($"aux-nu-check: ($n_err) ($e_word) in ($n_files) ($f_word); first: ($first.file): ($first_msg) at ($first.start)-($first.end)")
      }
    }
  }

  $rows
}

# Run `--ide-check` for one file and turn its JSON lines into records.
#
# Raises when the path does not exist or nu cannot read it, so a clean result
# always means "parsed", never "silently skipped". Duplicate diagnostics are
# dropped here (see aux-nu-check).
def check-file [
  exe: string
  file: string
  limit: int
] {
  if not ($file | path exists) {
    error make { msg: $"aux-nu-check: no such file: ($file)" }
  }
  if ($file | path type) != 'file' {
    error make { msg: $"aux-nu-check: not a file: ($file)" }
  }

  let result = (^$exe --no-config-file --ide-check $limit $file | complete)
  if $result.exit_code != 0 {
    let detail = (
      $result.stderr
      | ansi strip
      | lines
      | where { |l| ($l | str trim) != '' }
      | first
      | default 'nu --ide-check could not read the file'
    )
    error make { msg: $"aux-nu-check: ($file): ($detail)" }
  }

  let diagnostics = (
    $result.stdout
    | ansi strip
    | lines
    | where { |l| ($l | str trim) | str starts-with '{' }
    | each { |l| try { $l | from json } catch { null } }
    | where { |v| $v != null and (($v.type? | default '') == 'diagnostic') }
  )

  $diagnostics
  | reduce --fold [] { |d, acc|
      let span = ($d.span? | default {})
      let rec = {
        file: $file
        severity: ($d.severity? | default 'Error')
        message: ($d.message? | default '')
        start: ($span.start? | default 0)
        end: ($span.end? | default 0)
      }
      let seen = ($acc | any { |a|
          ($a.file == $rec.file) and ($a.severity == $rec.severity) and ($a.message == $rec.message) and ($a.start == $rec.start) and ($a.end == $rec.end)
        })
      if $seen { $acc } else { $acc | append $rec }
    }
}
