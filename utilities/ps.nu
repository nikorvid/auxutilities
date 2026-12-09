# Running PowerShell script files the way this repository does it.

use internal.nu [ps-exe]

# Run a PowerShell script file and capture its output.
#
# Resolves Windows PowerShell through `internal.nu`'s `ps-exe` (System32 or a
# real `pwsh`), never a bare `powershell` that PATH or the current directory
# could shadow. The script runs as
# `powershell -NoProfile -ExecutionPolicy Bypass -File <abs> <args...>`.
#
# A non-zero exit is a normal result: `ok` is false and `exit` carries the
# code. The only raises are an unknown script path, a path that is not a file,
# and a path that is not `.ps1`.
#
# `--timeout` is in seconds. When it is greater than 0 the child runs in a
# background job; if it has not finished in time the job is killed and the
# record reports `timed_out: true` with `exit: -1`.
#
# A dash-prefixed argument for the script needs Nushell's `--` separator, e.g.
# `aux-ps $script -- -Verify`; without it Nushell reads it as a flag of
# `aux-ps` itself.
#
# # Example
# > aux-ps 'scripts\make-fixtures.ps1' -- -Verify
# ╭─────────────┬──────────────────────────────────────────╮
# │ script      │ C:\repo\scripts\make-fixtures.ps1        │
# │ exit        │ 0                                        │
# │ ok          │ true                                     │
# │ stdout      │ same      pot.png (126 bytes)            │
# │ stderr      │                                          │
# │ duration_ms │ 231                                      │
# │ timed_out   │ false                                    │
# ╰─────────────┴──────────────────────────────────────────╯
export def aux-ps [
  script: string
  ...args: any
  --timeout: int = 0
]: nothing -> record<script: string, exit: int, ok: bool, stdout: string, stderr: string, duration_ms: int, timed_out: bool> {
  let abs = ($script | path expand)

  if not ($abs | path exists) {
    error make { msg: $"script not found: ($abs)" }
  }
  if ($abs | path type) != 'file' {
    error make { msg: $"not a file: ($abs)" }
  }
  let ext = ((($abs | path parse).extension | default '') | str lowercase)
  if $ext != 'ps1' {
    error make { msg: $"not a .ps1 script: ($abs)" }
  }
  if $timeout < 0 {
    error make { msg: $"--timeout must be >= 0, got ($timeout)" }
  }

  let exe = (ps-exe)
  let started = (date now)

  if $timeout == 0 {
    let r = (try {
        ^$exe -NoProfile -ExecutionPolicy Bypass -File $abs ...$args | complete
      } catch { |err|
        error make { msg: $"aux-ps: could not run ($abs): (error-text $err)" }
      })
    let elapsed = (((date now) - $started) / 1ms | math round | into int)
    return {
      script: $abs
      exit: $r.exit_code
      ok: ($r.exit_code == 0)
      stdout: $r.stdout
      stderr: $r.stderr
      duration_ms: $elapsed
      timed_out: false
    }
  }

  # A unique tag keeps this job's message out of any other mailbox traffic.
  let tag = (random int 1..2000000000)
  let limit = ($timeout * 1sec)
  # Send to the current job, not the root: aux-ps may itself run inside
  # `job spawn`, whose `job recv` reads that job's mailbox. `job id` is 0 in the
  # main thread.
  let caller = (job id)
  let job_id = (job spawn --auto-kill {
    # A spawn failure cannot cross `job recv` as an error, so send it as data
    # and raise it below with the script named instead of reporting a timeout.
    let outcome = (try {
        let r = (^$exe -NoProfile -ExecutionPolicy Bypass -File $abs ...$args | complete)
        {ok: true, code: $r.exit_code, out: $r.stdout, err: $r.stderr}
      } catch { |err|
        {ok: false, error: (error-text $err)}
      })
    # A late send after the caller has gone (timeout kill) must not print an
    # error of its own; the record is already reported by then.
    try { $outcome | job send $caller --tag $tag } catch { null }
  })

  let received = (try {
      {timed_out: false, msg: (job recv --tag $tag --timeout $limit)}
    } catch {
      {timed_out: true, msg: null}
    })

  let elapsed = (((date now) - $started) / 1ms | math round | into int)

  if $received.timed_out {
    # The job may have finished between the recv timeout and this kill.
    try { job kill $job_id } catch { null }
    return {
      script: $abs
      exit: -1
      ok: false
      stdout: ''
      stderr: ''
      duration_ms: $elapsed
      timed_out: true
    }
  }

  if not $received.msg.ok {
    error make { msg: $"aux-ps: could not run ($abs): ($received.msg.error)" }
  }

  {
    script: $abs
    exit: $received.msg.code
    ok: ($received.msg.code == 0)
    stdout: $received.msg.out
    stderr: $received.msg.err
    duration_ms: $elapsed
    timed_out: false
  }
}

# The human-readable message of a caught Nushell error record.
def error-text [err: any] {
  try { $err.msg } catch { try { $err | to nuon } catch { 'unknown error' } }
}
