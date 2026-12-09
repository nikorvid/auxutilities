#!/usr/bin/env nu

# Command-coverage check: every `aux-` command documented in INDEX.md must be
# mentioned by at least one runnable example.
#
# Command names are read from the executable lines of `examples/*.nu` only:
# comment lines and this checker are skipped, so a name buried in a header
# comment is not mistaken for a demonstrated command. Fixture directory names
# (`aux-example-...` in a comment) are ignored because they are not catalogue entries.
#
# Prints the coverage number, the missing commands, and exits non-zero when any
# command is undocumented. `--allow-missing` lists the exceptions that genuinely
# cannot be demonstrated here (a real modal dialog, a real desktop click); keep
# it empty unless the example is impossible to fixture safely.
#
# Usage:
#   nu examples/coverage.nu
#   nu examples/coverage.nu --allow-missing [aux-dialog-accept]
# Parse-time form of `$env.FILE_PWD`, so the check runs from any directory.
const here = (path self | path dirname)
const repo = ($here | path dirname)
use ($repo | path join 'mod.nu') *

const skip_files = ['coverage.nu' 'run-all.nu']

# Commands that cannot be exercised without a live desktop that this suite is
# not allowed to drive. Extend only with a written reason in the README.
export def exceptions [] { [] }

export def main [--allow-missing: list<string> = []] {
  let documented = (aux-catalog | get command | sort)
  let allowed = (($allow_missing | append (exceptions)) | uniq)

  let files = (
    ls $here | where name =~ '\.nu$' | get name
    | where { |f| ($f | path basename) not-in $skip_files }
    | sort
  )

  let mentioned = (
    $files
    | each { |f|
        open $f
        | lines
        | where { |line| not (($line | str trim) | str starts-with '#') }
      }
    | flatten
    | str join (char nl)
    | parse -r '(?<cmd>aux-[a-z0-9-]+)'
    | get cmd
    | where { |c| $c in $documented }
    | uniq
    | sort
  )

  let missing = ($documented | where { |c| not ($c in $mentioned) })
  let unexplained = ($missing | where { |c| not ($c in $allowed) })
  let covered = ($documented | length) - ($missing | length)

  print $"coverage: ($covered)/($documented | length) commands appear in ($files | length) example files"
  if not ($missing | is-empty) {
    print $"missing: ($missing | str join ', ')"
  }
  if not ($allowed | is-empty) {
    print $"allowed exceptions: ($allowed | str join ', ')"
  }

  if not ($unexplained | is-empty) {
    print $"unexplained: ($unexplained | str join ', ')"
    exit 1
  }
  print 'coverage: ok'
}
