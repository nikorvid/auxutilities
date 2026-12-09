#!/usr/bin/env nu

# aux-run / aux-time: argv spawning, captured streams, cwd and env isolation,
# stdin, and the timeout path.

use _assert.nu *
use ../utilities/run.nu *

let exe = ($nu.current-exe)

# The child is Nushell itself, so the tests need no external program. A script
# with a typed `main` proves an argv element containing a space survived: if it
# were split, Nushell would reject the extra argument instead of printing it.
let fixture = ($env.TEMP | path join $"auxutilities-run-test-($nu.pid)-(random int)")
mkdir $fixture
let args_script = ($fixture | path join 'args.nu')
"def main [x: string] { print $x }" | save --force $args_script

let failure = (try {
        # --- exit codes: a non-zero exit is a result, not a raise -----------

        let bad = (aux-run [$exe -c 'exit 3'])
        assert-equal $bad.exit 3 "exit code is captured"
        assert-equal $bad.ok false "non-zero exit is not ok"
        assert-equal $bad.timed_out false "non-zero exit did not time out"
        assert-equal ($bad.command | first) $exe "command echoes the argv list"
        assert-equal (($bad.duration_ms | describe)) 'int' "duration_ms is an integer"

        # --- streams -------------------------------------------------------

        let stdout_only = (aux-run [$exe -c 'print "out-only"'])
        assert-equal ($stdout_only.stdout | str trim) 'out-only' "stdout is captured"
        assert-equal ($stdout_only.stderr | str trim) '' "stderr is empty when unused"
        assert-equal $stdout_only.ok true "zero exit is ok"

        let stderr_only = (aux-run [$exe -c 'print --stderr "err-only"'])
        assert-equal ($stderr_only.stdout | str trim) '' "stdout is empty when unused"
        assert-equal ($stderr_only.stderr | str trim) 'err-only' "stderr is captured"

        let both = (aux-run [$exe -c 'print "o"; print --stderr "e"'])
        assert-equal ($both.stdout | str trim) 'o' "stdout with stderr present"
        assert-equal ($both.stderr | str trim) 'e' "stderr with stdout present"

        # --- cwd: used for the child, never leaked to the caller -----------

        let before = (pwd)
        let in_dir = (aux-run [$exe -c 'print (pwd)'] --cwd $fixture)
        assert-equal (($in_dir.stdout | str trim) | path expand | str lowercase) ($fixture | path expand | str lowercase) "--cwd is the child's directory"
        assert-equal $in_dir.cwd ($fixture | path expand) "record reports the cwd used"
        assert-equal (pwd) $before "--cwd does not leak into the caller"

        # --- preflight resolves a relative program in the child's cwd ------

        # `which` must run after `cd $target`: a relative program that exists
        # only under --cwd is not on the caller's cwd or PATH.
        let hi = ($fixture | path join 'hi.exe')
        cp (($env.SystemRoot | path join 'System32' 'cmd.exe')) $hi
        assert-true (($hi | path exists) and (((ls $hi | get 0.size) | into int) > 0)) "relative program fixture copied"
        let relative = (aux-run ['.\\hi.exe' '/c' 'echo relative-ok'] --cwd $fixture)
        assert-equal $relative.exit 0 "a relative program is found via --cwd"
        assert-true ($relative.stdout =~ 'relative-ok') "the relative program actually ran"

        # --- argv: a space stays inside one element ------------------------

        let spaced = (aux-run [$exe $args_script 'a b'])
        assert-equal $spaced.exit 0 "spaced argv element is one argument"
        assert-equal ($spaced.stdout | str trim) 'a b' "spaced argv element arrives intact"

        # --- stdin ---------------------------------------------------------

        let fed = (aux-run [$exe --stdin -c '$in | str trim'] --stdin 'hello stdin')
        assert-equal $fed.exit 0 "stdin child exits 0"
        assert-equal ($fed.stdout | str trim) 'hello stdin' "--stdin reaches the child"

        # Explicit empty text and no --stdin at all are both EOF, not a hang.
        let empty_fed = (aux-run [$exe --stdin -c '$in | str length'] --stdin '' --timeout 5)
        assert-equal $empty_fed.exit 0 "empty --stdin exits 0"
        assert-equal ($empty_fed.stdout | str trim) '0' "empty --stdin delivers an empty string"
        let no_stdin = (aux-run [$exe --stdin -c '$in | str length'] --timeout 5)
        assert-equal $no_stdin.timed_out false "absent --stdin is EOF, not a hang"
        assert-equal ($no_stdin.stdout | str trim) '0' "absent --stdin sees EOF"

        # --- envs: merged over the inherited environment --------------------

        let merge = (aux-run [$exe -c 'print $env.AUX_SPACE; print $env.AUX_EQ; print ($env.SystemRoot != null)'] --envs {AUX_SPACE: 'a b', AUX_EQ: 'x=y'})
        let merge_lines = ($merge.stdout | lines)
        assert-equal $merge_lines.0 'a b' "an --envs value with a space survives"
        assert-equal $merge_lines.1 'x=y' "an --envs value with = survives"
        assert-equal $merge_lines.2 'true' "--envs merges over the inherited environment"

        # --- envs ----------------------------------------------------------

        let envfed = (aux-run [$exe -c 'print $env.AUX_RUN_TEST'] --envs {AUX_RUN_TEST: 'from-flag'})
        assert-equal ($envfed.stdout | str trim) 'from-flag' "--envs reaches the child"

        # --- timeout -------------------------------------------------------

        let started = (date now)
        let slow = (aux-run [$exe -c 'sleep 5sec'] --timeout 1)
        let wall = (((date now) - $started) / 1ms | math round | into int)
        assert-equal $slow.timed_out true "timeout is reported"
        assert-equal $slow.exit (-1) "timed-out exit is -1"
        assert-equal $slow.ok false "timed-out run is not ok"
        assert-equal $slow.stdout '' "timed-out stdout is empty"
        assert-true ($wall >= 800) $"timeout returned after ~1s, took ($wall)ms"
        assert-true ($wall < 4000) $"timeout did not wait for the child, took ($wall)ms"

        # --- the timeout path works inside a background job ----------------

        # The job's result must be sent to the *current* job, not to the root
        # thread: with a hardcoded target this times out instead of returning
        # the child's record.
        let nested_tag = (random int)
        let nested_job = (job spawn --auto-kill {
            (aux-run [$exe -c 'print "nested"'] --timeout 5) | job send 0 --tag $nested_tag
          })
        let nested = (try { job recv --tag $nested_tag --timeout 30sec } catch { 'TIMEOUT' })
        assert-true (($nested | describe) =~ '^record') "aux-run inside job spawn returns a record"
        assert-equal $nested.exit 0 "nested run exits 0"
        assert-equal ($nested.stdout | str trim) 'nested' "nested run captures stdout"
        try { job kill $nested_job } catch { null }

        # The timeout branch inside a job: the killed job must still deliver a
        # record to the current job, not to the root thread.
        let nested_slow_tag = (random int)
        let nested_slow_job = (job spawn --auto-kill {
            (aux-run [$exe -c 'sleep 5sec'] --timeout 1) | job send 0 --tag $nested_slow_tag
          })
        let nested_slow = (try { job recv --tag $nested_slow_tag --timeout 30sec } catch { 'TIMEOUT' })
        assert-true (($nested_slow | describe) =~ '^record') "nested timeout returns a record"
        assert-equal $nested_slow.timed_out true "nested timeout is reported"
        assert-equal $nested_slow.exit (-1) "nested timeout exit is -1"
        try { job kill $nested_slow_job } catch { null }

        # --- timeout boundary: finishing near the deadline never raises ------

        for delay in ['800ms' '950ms' '1000ms' '1050ms'] {
            let near = (aux-run [$exe -c $"sleep ($delay)"] --timeout 1)
            assert-equal (($near.timed_out | describe)) 'bool' $"timeout boundary ($delay) returns a record"
        }

        # --- raises --------------------------------------------------------

        assert-raises { aux-run [] } --match 'must not be empty' "empty cmd raises"
        assert-raises { aux-run ['aux-run-no-such-program-xyz'] } --match 'program not found' "unspawnable program raises"

        # --- --cwd and --timeout argument guards --------------------------

        assert-raises { aux-run [$exe -c 'print 1'] --cwd 'C:/no/such/dir/at/all' } --match 'does not exist' "a missing --cwd raises by name"
        assert-raises { aux-run [$exe -c 'print 1'] --cwd $hi } --match 'not a directory' "a file as --cwd raises by name"
        assert-raises { aux-run [$exe -c 'print 1'] --timeout (-1) } --match 'must be >= 0' "a negative --timeout raises"

        let t0 = (date now)
        let forever = (aux-run [$exe -c 'sleep 300ms'] --timeout 0)
        let forever_wall = (((date now) - $t0) / 1ms | math round | into int)
        assert-equal $forever.exit 0 "timeout 0 waits for the child"
        assert-equal $forever.timed_out false "timeout 0 is not a timeout"
        assert-true ($forever_wall >= 250) $"timeout 0 waited ($forever_wall)ms"

        # --- large output is captured whole, not truncated -----------------

        let big = (aux-run [$exe -c 'print ("x" | fill --width 100000 --character x)'])
        assert-true (($big.stdout | str length) >= 100000) "large stdout is captured whole"

        # --- a spawn failure names the program, even on the timeout path ---

        let fake = ($fixture | path join 'fake.exe')
        'not an executable' | save --force $fake
        assert-raises { aux-run ['.\\fake.exe'] --cwd $fixture } --match 'could not run .*fake\.exe' "immediate spawn failure names the program"
        let t1 = (date now)
        assert-raises { aux-run ['.\\fake.exe'] --cwd $fixture --timeout 5 } --match 'could not run .*fake\.exe' "timeout-path spawn failure names the program"
        let spawn_wall = (((date now) - $t1) / 1ms | math round | into int)
        assert-true ($spawn_wall < 4000) $"a spawn failure does not pose as a ($spawn_wall)ms timeout"

        # --- aux-time ------------------------------------------------------

        let fast = (aux-time { 1 + 1 })
        assert-equal $fast.result 2 "aux-time returns the closure's value"
        assert-equal (($fast.ms | describe)) 'int' "aux-time ms is an integer"
        assert-true ($fast.ms >= 0) "aux-time ms is not negative"

        let slow_time = (aux-time { sleep 100ms })
        assert-true ($slow_time.ms >= 80) $"aux-time measures a sleep, got ($slow_time.ms)ms"

        null
    } catch { |err|
        ($err.msg? | default "assertion failed")
    })

rm -rf $fixture
assert-equal ($fixture | path exists) false "fixture is cleaned up"

if not ($failure | is-empty) {
    error make { msg: $failure }
}

print 'run tests: aux-run and aux-time ok'
