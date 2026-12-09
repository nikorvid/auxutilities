#!/usr/bin/env nu

# Discover and run every *_test.nu file in the tests directory.
#
# Each file runs in its own `--no-config-file` child process inside a background
# job, so a hung test (PowerShell, a port poll, a GUI call) is bounded by
# --timeout instead of blocking the suite forever. A file that exits 0 but
# prints nothing is reported as `PASS (silent)` and fails the run when every
# passing file was silent (or when --strict is given). A first stdout line of
# `SKIP` marks a deliberately gated file and counts as neither pass nor fail.
#
# Usage:
#   nu tests/run-tests.nu                      # every tests/**/*_test.nu
#   nu tests/run-tests.nu --timeout 30 --strict
#   nu tests/run-tests.nu tests/asset_test.nu  # run only the named files

export def main [
  ...files: string        # optional explicit test files instead of the glob
  --timeout: int = 120   # per-file wall-clock limit, seconds
  --strict               # fail if any passing file printed nothing
] {
  if $timeout < 1 {
    error make { msg: $"--timeout must be >= 1, got ($timeout)" }
  }

  let repo_root = ($env.FILE_PWD | path dirname)
  cd $repo_root

  let test_files = (if ($files | is-empty) {
      glob "tests/**/*_test.nu" | sort
    } else {
      $files | each { |f| $f | path expand } | sort
    })

  if ($test_files | is-empty) {
    print "No *_test.nu files found."
    exit 1
  }

  let exe = ($nu.current-exe)
  let limit = ($timeout * 1sec)

  mut passed = 0
  mut skipped = 0
  mut failed = 0
  mut silent = 0

  for file in $test_files {
    let display = (do -i { $file | path relative-to $repo_root } | default $file)
    let f = $file
    let tag = ($passed + $skipped + $failed + 1)
    let started = (date now)

    # Run the child in a job; it reports its captured result back with a unique
    # tag so a late message from a killed job cannot be read by a later file.
    let job_id = (job spawn --auto-kill {
        let r = (^$exe --no-config-file $f | complete)
        {code: $r.exit_code, out: $r.stdout, err: $r.stderr}
        | job send 0 --tag $tag
      })

    let received = (try {
        {timed_out: false, msg: (job recv --tag $tag --timeout $limit)}
      } catch {
        {timed_out: true, msg: null}
      })

    let elapsed = (((date now) - $started) / 1ms | math round | into int)

    if $received.timed_out {
      # The child can finish between the recv deadline and this kill; killing a
      # job that already ended raises, and a timeout must still be reported.
      try { job kill $job_id } catch { }
      $failed += 1
      print $"FAIL  ($display)  ($elapsed)ms  \(timeout after ($timeout)s\)"
      continue
    }

    let result = ($received.msg)
    let out = ($result.out | default '' | str trim)
    let err = ($result.err | default '' | str trim)
    let first_line = ($out | lines | first | default '')

    if ($result.code == 0) and ($first_line =~ '^SKIP\b') {
      $skipped += 1
      print $"SKIP  ($display)  ($elapsed)ms"
      continue
    }

    if ($result.code == 0) {
      $passed += 1
      if ($out | is-empty) {
        $silent += 1
        print $"PASS \(silent\)  ($display)  ($elapsed)ms"
      } else {
        print $"PASS  ($display)  ($elapsed)ms"
      }
    } else {
      $failed += 1
      print $"FAIL  ($display)  ($elapsed)ms"
      if not ($err | is-empty) {
        print $err
      }
    }
  }

  print $"($test_files | length) files, ($passed) passed, ($skipped) skipped, ($failed) failed"

  mut bad = ($failed > 0)
  if ($passed > 0) and ($silent == $passed) {
    $bad = true
    print $"silent failure: all ($passed) passing files printed nothing; assertions may not have run"
  } else if $strict and ($silent > 0) {
    $bad = true
    print $"strict: ($silent) passing files printed nothing"
  }

  if $bad { exit 1 }
}
