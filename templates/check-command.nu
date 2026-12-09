# TEMPLATE — copy this file to `utilities/<group>.nu` for a *checking* command.
#
# Use this instead of `module.nu` when the command validates something and
# reports what is wrong, like `aux-nu-check` and `aux-name-check`. A checker is
# shaped for a gate, which changes four rules:
#
#   1. It returns findings, it does not raise by default. A checker that throws
#      on the first problem cannot report the rest, and cannot be called from
#      code that wants to inspect the result before deciding.
#   2. `--fail` is the gate: scan everything first, then raise one line listing
#      the counts. That is the form a pre-commit hook or CI wants, and it still
#      gives a full report to a caller that omits the flag.
#   3. Unreadable input is a `skipped` row, not an exception and not silence.
#      Raising on one binary file aborts the whole run; dropping it quietly
#      reports "clean" for something never read. Both are false results.
#   4. Say what you cannot check. A checker that pretends to understand
#      semantics it does not parse will pass broken input.
#
# Every row is `{file, line, kind, message}`:
#   kind: 'finding'  a rule violation; `line` is 1-based
#   kind: 'skipped'  input that could not be inspected; `line` is null
# Keeping skips in the same list is deliberate: an empty list then always means
# "read and clean", never "there was nothing I could read".
#
# The example rule flags trailing whitespace. Replace `findings-in` with your
# rule; keep the return shape so callers and tests stay uniform.
#
# Honest limits of this example: it does not parse the language, so trailing
# whitespace inside a string literal is reported too. It only inspects text
# `open-text` can decode; undecodable bytes are skipped, not guessed at.

# `../utilities/` keeps this file parseable while it sits in templates/. Once
# copied to `utilities/<group>.nu`, simplify it to `use internal.nu [open-text]`;
# both spellings resolve to the same file.
use ../utilities/internal.nu [open-text]

# One skipped input, as a row rather than an exception. `line` is null because
# no line was inspected; the reason is what the caller needs.
def skipped [file: string, reason: string] {
  [{file: $file, line: null, kind: 'skipped', message: $reason}]
}

# Rule: a line ends with a space or a tab. Returns 1-based findings.
def findings-in [file: string, text: string] {
  $text
  | lines
  | enumerate
  | where { |row|
      let line = $row.item
      ($line | str ends-with ' ') or ($line | str ends-with (char tab))
    }
  | each { |row|
      {file: $file, line: ($row.index + 1), kind: 'finding', message: 'trailing whitespace'}
    }
}

# Check every file and return findings and skips as data.
#
# An empty input list returns an empty list, not an error: a checker called
# with nothing to check has nothing to report. A missing path, a directory or a
# binary file becomes a `skipped` row naming the file and the reason.
#
# `--fail` raises only when a `finding` exists, after the whole scan. Skips do
# not fail the gate: a checker cannot turn "I could not read this" into "this
# is broken". A gate that must reject skips too can filter the returned rows on
# `kind == 'skipped'` itself.
#
# # Example
# > aux-check-example [README.md]
# []
# > aux-check-example [README.md] --fail
export def aux-check-example [
  files: list<string> # files to check
  --fail              # raise when at least one finding exists
] : nothing -> list<record> {
  if ($files | is-empty) {
    return []
  }

  let rows = (
    $files
    | each { |file|
        if not ($file | path exists) {
          skipped $file 'no such file or directory'
        } else if ($file | path type) != 'file' {
          skipped $file 'not a regular file'
        } else {
          let text = (open-text $file)
          if $text == null {
            skipped $file 'not readable as text; binary or unknown encoding'
          } else {
            findings-in $file $text
          }
        }
      }
    | flatten
  )

  if $fail {
    let findings = ($rows | where kind == 'finding')
    if not ($findings | is-empty) {
      let n_findings = ($findings | length)
      let n_files = ($findings | get file | uniq | length)
      let n_skipped = (($rows | where kind == 'skipped') | length)
      let finding_word = (if $n_findings == 1 { 'finding' } else { 'findings' })
      let file_word = (if $n_files == 1 { 'file' } else { 'files' })
      error make {
        msg: $"aux-check-example: ($n_findings) ($finding_word) in ($n_files) ($file_word); ($n_skipped) skipped"
      }
    }
  }

  $rows
}
