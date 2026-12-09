# Checking the `nu` code samples in Markdown documentation.
#
# Extract the fenced Nushell blocks (`nu`, `nushell`, or a `nu ...` info
# string), run each in a fresh Nushell, and report one result per block. A
# non-zero exit is data, not an exception; `--fail` turns any failing block into
# a single raise so a docs check can gate CI.

use run.nu [aux-run]
use internal.nu [fence-language open-text]

# Repository root, from this module's location: docs samples are written to be
# run from the root.
const repo_root = ((path self | path dirname) | path dirname)

# A sample that runs longer than this is reported as a failure. Kept as a
# constant rather than a flag because the signature is fixed; a hung sample
# must not hang the docs check.
const sample_timeout = 60

# Run every fenced `nu` block in one or more Markdown files.
#
# Returns `{files, checked, skipped, results}`, where `files` is the number of
# input paths, `checked` the blocks actually run, `skipped` the blocks excluded
# by the rules below, and `results` one `{file, block, status, exit, detail}`
# record per `nu` block (`block` is the 1-based index among `nu` blocks only —
# `sh`, `js` and other fences are not counted or reported). `file` is absolute.
#
# `status` is `pass`, `fail` or `skip`. `exit` is the child's exit code for
# `pass`/`fail` and `null` for `skip`. `detail` is empty for a pass, the last
# three lines of combined stdout/stderr for a fail (or a timeout note), and the
# named rule for a skip.
#
# Skip rules, deliberately conservative — running a sample full of placeholders
# would report a failure that is really an incomplete example:
#   - any line contains `# skip-check`;
#   - a placeholder token such as `<path>` or `<PID>` (an angle-bracket word,
#     case-insensitive; Nushell type annotations like `list<string>` are not
#     placeholders and do not match);
#   - a line whose trimmed content is exactly `...`;
#   - a line ending in the ellipsis character `…`.
#
# Each block runs as `nu --no-config-file -c <code>` in the repository root,
# with a 60 second limit. A missing path raises; a file with no `nu` blocks
# contributes three zeroes and no results. With `--fail` the call raises after
# the scan, naming the first failing block, so the report is still printed by
# the caller if it wants it.
#
# # Example
# > aux-doc-samples ['SKILL.md' 'templates/WALKTHROUGH.md'] --fail
export def aux-doc-samples [
  files: list<string>  # Markdown files to scan
  --fail               # raise when any block fails
] {
  if ($files | is-empty) {
    error make { msg: 'aux-doc-samples: files must not be empty' }
  }

  let exe = ($nu.current-exe)
  mut results = []
  mut checked = 0
  mut skipped = 0

  for given in $files {
    let path = ($given | path expand)
    if not ($path | path exists) {
      error make { msg: $"aux-doc-samples: no such file: ($path)" }
    }
    if ($path | path type) != 'file' {
      error make { msg: $"aux-doc-samples: not a file: ($path)" }
    }

    let text = (open-text $path)
    if $text == null {
      error make { msg: $"aux-doc-samples: not readable text: ($path)" }
    }
    let blocks = (nu-blocks ($text | lines))
    for item in $blocks {
      let reason = (skip-reason $item.code)
      if $reason != null {
        $skipped += 1
        $results = ($results | append {
          file: $path
          block: $item.block
          status: 'skip'
          exit: null
          detail: $reason
        })
        continue
      }

      $checked += 1
      let run = (aux-run [$exe '--no-config-file' '-c' $item.code] --cwd $repo_root --timeout $sample_timeout)
      let detail = (if $run.ok {
          ''
        } else if $run.timed_out {
          $"timeout after ($sample_timeout)s"
        } else {
          ($run.stdout + $run.stderr | str trim | lines | last 3 | str join (char nl))
        })
      let status = (if $run.ok { 'pass' } else { 'fail' })
      $results = ($results | append {
        file: $path
        block: $item.block
        status: $status
        exit: $run.exit
        detail: $detail
      })
    }
  }

  let report = {
    files: ($files | length)
    checked: $checked
    skipped: $skipped
    results: $results
  }

  if $fail {
    let bad = ($results | where status == 'fail')
    if not ($bad | is-empty) {
      let first = ($bad | first)
      error make {
        msg: $"aux-doc-samples: ($bad | length) of ($checked) blocks failed; first: ($first.file) block ($first.block)"
      }
    }
  }

  $report
}

# The Nushell fenced blocks of a Markdown file, numbered in order.
#
# Opening fences are recognised by `internal.nu`'s `fence-language`, the same
# rule `aux-name-check` uses: `nu`, `nushell`, or a `nu ...` info string. Other
# languages (`sh`, `js`, `nu-whatever`) are ignored. The block ends at the next
# line starting with three backticks. An unterminated fence yields no block — a
# truncated document is not a sample.
def nu-blocks [lines: list<string>] {
  mut blocks = []
  mut code = []
  mut open = false
  mut number = 0

  for line in $lines {
    let t = ($line | str trim)
    if not $open {
      if ((fence-language $t) == 'nu') {
        $open = true
        $code = []
        $number += 1
      }
    } else if ($t | str starts-with '```') {
      $open = false
      $blocks = ($blocks | append {
        block: $number
        code: ($code | str join (char nl))
      })
      $code = []
    } else {
      $code = ($code | append $line)
    }
  }

  $blocks
}

# Why a block must not be run, or null when it should be.
def skip-reason [code: string] {
  if ($code | str contains '# skip-check') {
    return 'skip: # skip-check'
  }
  # `<path>`, `<PID>` and friends. Matching is case-insensitive, and the
  # lookbehind keeps type annotations such as `list<string>` and
  # `record<a: int>` from counting as placeholders.
  if ($code =~ '(?i)(?<![\w])<[a-z][a-z0-9 ._-]*>') {
    return 'skip: placeholder'
  }
  if ($code | lines | any { |line| ($line | str trim) == '...' }) {
    return 'skip: bare ...'
  }
  if ($code | lines | any { |line| ($line | str trim | str ends-with '…') }) {
    return 'skip: line ends in …'
  }
  null
}
