#!/usr/bin/env nu

use _assert.nu *
use ../utilities/ps.nu *

let dir = ([$env.TEMP $"demo-ps-test-($nu.pid)"] | path join)
mkdir $dir

def write-body [dir: string, name: string, body: string] {
    $body | save --force ([$dir $name] | path join)
}

def repo-root [] {
    ($env.FILE_PWD | path dirname)
}

try {
    write-body $dir 'out.ps1' 'Write-Output "hello from ps"'
    write-body $dir 'err.ps1' '[Console]::Error.WriteLine("boom from stderr")'
    write-body $dir 'exit3.ps1' 'exit 3'
    write-body $dir 'sleep.ps1' 'Start-Sleep -Seconds 10'
    write-body $dir 'args.ps1' 'param([string]$Name) Write-Output "arg=$Name"'
    write-body $dir 'notes.txt' 'not a powershell script'

    let expected_columns = [duration_ms exit ok script stderr stdout timed_out]

    # --- stdout, shape, absolute path ---
    let out = (aux-ps ([$dir 'out.ps1'] | path join))
    assert-equal (($out | columns | sort)) $expected_columns "record shape"
    assert-equal $out.script ($out.script | path expand) "script path is absolute"
    assert-equal $out.exit 0 "stdout script exits 0"
    assert-equal $out.ok true "stdout script is ok"
    assert-equal $out.timed_out false "stdout script did not time out"
    assert-true (($out.stdout | str contains 'hello from ps')) "captures stdout"
    assert-equal ($out.stderr | str trim) '' "stdout script has no stderr"
    assert-equal ($out.duration_ms | describe) 'int' "duration is an int"
    assert-true ($out.duration_ms >= 0) "duration is non-negative"

    # --- arguments are forwarded ---
    let with_args = (aux-ps ([$dir 'args.ps1'] | path join) 'world')
    assert-equal $with_args.ok true "args script is ok"
    assert-true (($with_args.stdout | str contains 'arg=world')) "forwards args"

    # --- stderr is captured, not fatal ---
    let err = (aux-ps ([$dir 'err.ps1'] | path join))
    assert-equal $err.exit 0 "stderr script exits 0"
    assert-equal $err.ok true "stderr does not make the result fail"
    assert-true (($err.stderr | str contains 'boom from stderr')) "captures stderr"
    assert-equal ($err.stdout | str trim) '' "stderr script has no stdout"

    # --- non-zero exit is a result, not a raise ---
    let bad = (aux-ps ([$dir 'exit3.ps1'] | path join))
    assert-equal $bad.exit 3 "propagates exit code"
    assert-equal $bad.ok false "non-zero exit is not ok"
    assert-equal $bad.timed_out false "non-zero exit is not a timeout"

    # --- timeout kills the job and reports exit -1 ---
    let slow = (aux-ps ([$dir 'sleep.ps1'] | path join) --timeout 1)
    assert-equal $slow.timed_out true "slow script timed out"
    assert-equal $slow.exit (-1) "timed-out exit is -1"
    assert-equal $slow.ok false "timed-out result is not ok"
    assert-true ($slow.duration_ms >= 500) "timeout waited"
    assert-true ($slow.duration_ms < 15000) "timeout did not hang"

    # --- a job-wrapped timeout inside another job returns, never hangs ----
    let nested_tag = (random int)
    let nested_job = (job spawn --auto-kill {
        (aux-ps ([$dir 'sleep.ps1'] | path join) --timeout 1) | job send 0 --tag $nested_tag
      })
    let nested = (try { job recv --tag $nested_tag --timeout 30sec } catch { 'TIMEOUT' })
    assert-true (($nested | describe) =~ '^record') "nested aux-ps timeout returns a record"
    assert-equal $nested.timed_out true "nested aux-ps timeout is reported"
    assert-equal $nested.exit (-1) "nested aux-ps timeout exit is -1"
    try { job kill $nested_job } catch { null }

    # --- failures carry their cause; silent success stays silent --------
    write-body $dir 'syntax.ps1' 'Write-Output "unterminated'
    write-body $dir 'empty.ps1' ''

    let syntax = (aux-ps ([$dir 'syntax.ps1'] | path join))
    assert-equal $syntax.ok false "a syntax error is not ok"
    assert-true ($syntax.exit != 0) "a syntax error exits non-zero"
    assert-true (($syntax.stderr | str contains 'char')) "a syntax error names its cause"

    let silent = (aux-ps ([$dir 'empty.ps1'] | path join))
    assert-equal $silent.exit 0 "an empty script exits 0"
    assert-equal $silent.ok true "an empty script is ok"
    assert-equal ($silent.stdout | str trim) '' "an empty script has no stdout"
    assert-equal ($silent.stderr | str trim) '' "an empty script has no stderr"

    # --- only bad paths raise ---
    assert-raises { aux-ps ([$dir 'missing.ps1'] | path join) } --match 'not found'
    assert-raises { aux-ps ([$dir 'notes.txt'] | path join) } --match 'not a .ps1'
    assert-raises { aux-ps $dir } --match 'not a file'

    # --- a real script in this repository ---
    let fixtures = ((repo-root) | path join 'scripts' 'make-fixtures.ps1')
    let verify = (aux-ps $fixtures -- -Verify)
    assert-true $verify.ok $"repo fixture check is ok: exit code ($verify.exit), stdout: ($verify.stdout | str trim), stderr: ($verify.stderr | str trim)"
    assert-equal $verify.exit 0 "repo fixture check exits 0"
    assert-true (($verify.stdout | str contains 'same')) "repo fixture check reports fixtures"
} catch { |e|
    try { rm -rf $dir } catch { null }
    error make { msg: ($e.msg | default 'ps test failed') }
}

rm -rf $dir
print 'ps tests: aux-ps ok'
