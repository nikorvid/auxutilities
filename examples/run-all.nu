#!/usr/bin/env nu

# Run every example as a child process, then the coverage check, and exit
# non-zero if anything failed.
#
# Each example runs in its own `--no-config-file` child inside a background job,
# so a stuck PowerShell fixture or port poll is bounded by --timeout instead of
# hanging the run. Output from a passing example is suppressed (the examples
# print a lot); a failure prints the child's stderr.
#
# Paths are derived from this file, not the working directory, so the runner
# works from the repository root, from examples/, or from anywhere else.
#
# Usage:
#   nu examples/run-all.nu
#   nu examples/run-all.nu --timeout 30
#   nu examples/run-all.nu --list
#   nu examples/run-all.nu --filter log

export def main [
  --timeout: int = 180  # per-child wall-clock limit, seconds
  --list                # print the selected check names and exit
  --filter: string = '' # only examples whose filename contains this text
] {
  if $timeout < 1 {
    error make { msg: $"--timeout must be >= 1, got ($timeout)" }
  }

  let here = $env.FILE_PWD
  let exe = ($nu.current-exe)
  let limit = ($timeout * 1sec)

  let examples = (
    ls $here
    | where { |r| ($r.name | path basename) =~ '^\d\d-.*\.nu$' }
    | get name
    | sort
    | where { |f|
        (($filter | is-empty)
          or (($f | path basename) | str contains $filter --ignore-case))
      }
  )
  let coverage = ($here | path join 'coverage.nu')
  # A filter selects individual examples; coverage spans the whole set, so it is
  # only meaningful for an unfiltered run.
  let filtered = (not ($filter | is-empty))
  let checks = (
    if $filtered {
      $examples
    } else {
      $examples | append $coverage
    }
  )

  if ($checks | is-empty) {
    let why = (if $filtered { $"no example matches --filter '($filter)'" } else { 'no NN-*.nu examples found' })
    print $"FAIL  runner  \(($why)\)"
    exit 1
  }

  if $list {
    print ($checks | each { |f| $f | path basename } | str join (char nl))
    exit 0
  }

  mut passed = 0
  mut failed = 0
  mut tag = 0

  for file in $checks {
    let is_coverage = ($file == $coverage)
    let label = (if $is_coverage { 'coverage.nu' } else { $file | path basename })
    if not ($file | path exists) {
      $failed += 1
      print $"FAIL  ($label)  \(not found\)"
      continue
    }

    $tag += 1
    let this_tag = $tag
    let started = (date now)
    let job_id = (job spawn --auto-kill {
        let r = (^$exe --no-config-file $file | complete)
        {code: $r.exit_code, out: $r.stdout, err: $r.stderr}
        | job send 0 --tag $this_tag
      })

    let received = (try {
        {timed_out: false, msg: (job recv --tag $this_tag --timeout $limit)}
      } catch {
        {timed_out: true, msg: null}
      })
    let elapsed = (((date now) - $started) / 1ms | math round | into int)

    if $received.timed_out {
      # The child can finish between the recv deadline and this kill; killing a
      # job that already ended raises, and a timeout must still be reported.
      try { job kill $job_id } catch { }
      $failed += 1
      print $"FAIL  ($label)  ($elapsed)ms  \(timeout after ($timeout)s\)"
      continue
    }

    let result = ($received.msg)
    if $result.code == 0 {
      $passed += 1
      print $"PASS  ($label)  ($elapsed)ms"
    } else {
      $failed += 1
      print $"FAIL  ($label)  ($elapsed)ms"
      let err = ($result.err | default '' | str trim)
      if not ($err | is-empty) { print $err }
    }
  }

  let total = ($checks | length)
  let summary = (
    if $filtered {
      $"($total) checks \(filter '($filter)'\), ($passed) passed, ($failed) failed"
    } else {
      $"($examples | length) examples + coverage = ($total) checks, ($passed) passed, ($failed) failed"
    }
  )
  print $summary
  if $failed > 0 { exit 1 }
}
