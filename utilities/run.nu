# Running child processes and timing closures.
#
# Both commands work on argv lists rather than shell strings: there is no
# quoting layer to get wrong, and an argument containing a space stays one
# argument.

# Run an external program and capture its result.
#
# Returns `{command, cwd, exit, ok, stdout, stderr, duration_ms, timed_out}`.
# `command` is the argv list as given, `cwd` the directory the child ran in,
# `exit` the child's exit code (`-1` when it timed out), and `ok` is
# `exit == 0`. A non-zero exit is a normal result, not a raise; only an empty
# argv, a missing `--cwd`, or a program that cannot be found raises.
#
# argv is passed straight to the child, so an element with a space in it stays
# a single argument. `--cwd` changes directory only for the duration of the
# spawn (inside a closure), so the caller's `$env.PWD` is unchanged when the
# command returns. `--envs` is merged over the inherited environment for the
# child only. `--stdin` is piped to the child (a child that reads stdin must
# opt in, e.g. `nu --stdin -c '$in | str trim'`); without it the child sees
# closed stdin.
#
# With `--timeout` above zero the child runs inside a background job and is
# killed when the deadline passes; the result then has `exit: -1`,
# `timed_out: true` and empty streams. With the default `0` it runs to
# completion.
#
# `duration_ms` is measured with `date now` around the whole spawn. That is a
# wall-clock reading, not a monotonic timer: a system clock step (NTP, manual
# change, DST) can make it short, long, or even negative. Do not treat it as a
# deadline or a benchmark on a machine whose clock moves.
#
# # Example
# > aux-run ['git' 'status' '--short'] --cwd C:\repo
# > aux-run [$nu.current-exe '-c' 'exit 3']
# > aux-run ['nu' '-c' 'sleep 5sec'] --timeout 1
export def aux-run [
  cmd: list<string>            # program and arguments; never a shell string
  --cwd: string                # directory for the child; default: current directory
  --timeout: int = 0           # seconds; 0 = wait forever
  --stdin: string              # text piped to the child's stdin
  --envs: record = {}          # extra environment variables for the child
] {
  if ($cmd | is-empty) {
    error make { msg: 'aux-run: cmd must not be empty' }
  }
  if $timeout < 0 {
    error make { msg: $"aux-run: --timeout must be >= 0, got ($timeout)" }
  }

  let prog = ($cmd | first)
  let args = ($cmd | skip 1)
  let target = (if $cwd == null { pwd } else { $cwd | path expand })
  if not ($target | path exists) {
    error make { msg: $"aux-run: --cwd does not exist: ($target)" }
  }
  if ($target | path type) != 'dir' {
    error make { msg: $"aux-run: --cwd is not a directory: ($target)" }
  }

  # Preflight the program: spawning a missing executable is reported by
  # Nushell as an engine error that a background job cannot deliver, so the
  # caller would see a timeout instead of "not found". `which` honours the
  # child's PATH and runs in the child's cwd, so a relative program
  # (`.\hi.exe` with `--cwd $dir`) is resolved where the child will run, not
  # where the caller happens to be.
  let found = (do {
      cd $target
      with-env $envs { which $prog }
    } | where type == 'external')
  if ($found | is-empty) {
    error make { msg: $"aux-run: program not found: ($prog)" }
  }

  let started = (date now)

  if $timeout == 0 {
    let captured = (try {
        capture $prog $args $target $stdin $envs
      } catch { |err|
        error make { msg: $"aux-run: could not run ($prog): (error-text $err)" }
      })
    let elapsed = (elapsed-ms $started)
    return {
      command: $cmd
      cwd: $target
      exit: ($captured.exit_code | default (-1))
      ok: (($captured.exit_code | default (-1)) == 0)
      stdout: ($captured.stdout | default '')
      stderr: ($captured.stderr | default '')
      duration_ms: $elapsed
      timed_out: false
    }
  }

  let limit = ($timeout * 1sec)
  let tag = (random int)
  # Send the result to *this* job, not to the root thread: aux-run may itself be
  # called from inside `job spawn`, and `job recv` there reads that job's
  # mailbox. `job id` is 0 in the main thread.
  let caller = (job id)
  let job_id = (job spawn --auto-kill {
      # A spawn failure (an .exe that is not one, permission denied) cannot be
      # delivered as an error across `job recv`, so it would look like a
      # timeout. Send it as data and raise it below with the program named.
      let outcome = (try {
          {ok: true, value: (capture $prog $args $target $stdin $envs)}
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
  let elapsed = (elapsed-ms $started)

  if $received.timed_out {
    # The child can finish between the recv deadline and this kill, and killing
    # a job that already ended raises; a timeout must still return a record.
    try { job kill $job_id } catch { null }
    return {
      command: $cmd
      cwd: $target
      exit: -1
      ok: false
      stdout: ''
      stderr: ''
      duration_ms: $elapsed
      timed_out: true
    }
  }

  if not $received.msg.ok {
    error make { msg: $"aux-run: could not run ($prog): ($received.msg.error)" }
  }
  let captured = ($received.msg.value)
  {
    command: $cmd
    cwd: $target
    exit: ($captured.exit_code | default (-1))
    ok: (($captured.exit_code | default (-1)) == 0)
    stdout: ($captured.stdout | default '')
    stderr: ($captured.stderr | default '')
    duration_ms: $elapsed
    timed_out: false
  }
}

# Time a closure and return its value.
#
# Returns `{ms, result}`, where `ms` is whole milliseconds elapsed and `result`
# is whatever the closure produced. A closure that raises propagates its error;
# the partial timing is not reported.
#
# Like aux-run, the measurement is wall-clock (`date now`), not monotonic: a
# clock step can distort it, so use it for "how long did this take here", not
# for billing or for enforcing a deadline.
#
# # Example
# > aux-time { sleep 50ms }
# {ms: 52, result: null}
export def aux-time [closure: closure] {
  let started = (date now)
  let result = (do $closure)
  {ms: (elapsed-ms $started), result: $result}
}

# Spawn the child with the caller's cwd and environment untouched.
#
# `cd` and `with-env` run inside a closure, so neither leaks back into the
# caller's shell state. `complete` captures stdout, stderr and the exit code.
def capture [
  prog: string
  args: list<string>
  cwd: string
  stdin: any
  extra: record
] {
  do {
    cd $cwd
    with-env $extra {
      if $stdin == null {
        do { ^$prog ...$args } | complete
      } else {
        $stdin | do { ^$prog ...$args } | complete
      }
    }
  }
}

# Whole milliseconds since a `date now` reading, rounded.
def elapsed-ms [started: datetime] {
  (((date now) - $started) / 1ms | math round | into int)
}

# The human-readable message of a caught Nushell error record.
def error-text [err: any] {
  try { $err.msg } catch { try { $err | to nuon } catch { 'unknown error' } }
}
