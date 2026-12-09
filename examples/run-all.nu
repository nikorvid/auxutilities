#!/usr/bin/env nu

# Run every example as a child process, then the coverage check, and exit
# non-zero if anything failed.
#
# Each example runs in its own `--no-config-file` child inside a background job,
# so a stuck PowerShell fixture or port poll is bounded by --timeout instead of
# hanging the run. Output from a passing example is suppressed (the examples
# print a lot); a failure prints the child's stderr.
#
# Usage:
#   nu examples/run-all.nu
#   nu examples/run-all.nu --timeout 30

export def main [
  --timeout: int = 180  # per-child wall-clock limit, seconds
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
  )
  let coverage = ($here | path join 'coverage.nu')

  if ($examples | is-empty) {
    print 'No NN-*.nu examples found.'
    exit 1
  }

  mut passed = 0
  mut failed = 0
  mut tag = 0

  for file in ($examples | append $coverage) {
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
      job kill $job_id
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

  let total = ($examples | length) + (if ($coverage | path exists) { 1 } else { 0 })
  print $"($examples | length) examples + coverage = ($total) checks, ($passed) passed, ($failed) failed"
  if $failed > 0 { exit 1 }
}
