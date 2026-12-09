#!/usr/bin/env nu

# running-things.nu — run a program, time a step, drive a .ps1, and pass a
# dash-prefixed argument through `--`.
#
# Copy a line into a REPL, or run the whole file for live examples. Nothing here
# touches the network or the tracked tree: the programs spawned are this
# interpreter, and the .ps1 lives in $env:TEMP and is removed at the end.
#     nu snippets/running-things.nu
#
# Lines containing <placeholders> are commented out: edit, then uncomment.
#
# The commands come from ../mod.nu. In a bare REPL:
#     use C:\workspace2\auxutilities\mod.nu *

use ../mod.nu *

# ============================================================
# --- 1. run a command and keep the whole result
# ============================================================
# aux-run takes an ARGV LIST, never a shell string: no quoting layer, and an
# argument with a space in it stays one argument.
# aux-run ['cargo' 'test' '--quiet']
# aux-run ['dub' 'build'] --cwd <repo>
# A non-zero exit is a result, not a raise:
# {command, cwd, exit, ok, stdout, stderr, duration_ms, timed_out}

let failed = (aux-run [$nu.current-exe '-c' 'print -e oops; exit 3'])
print ($failed | select exit ok stderr)
# stdout and stderr are BOTH in the record, so a failing build keeps the error:
if not $failed.ok {
  print $"captured exit ($failed.exit): ($failed.stderr | str trim)"
}

# ============================================================
# --- 2. cap a command that might hang
# ============================================================
# --timeout is seconds; 0 (the default) waits forever. On timeout the child is
# killed and the record says exit: -1, timed_out: true.
# aux-run ['cargo' 'install' '--path' '.'] --timeout 300
let killed = (aux-run [$nu.current-exe '-c' 'sleep 5sec'] --timeout 1)
print ($killed | select exit ok timed_out)   # exit -1, ok false, timed_out true

# --stdin pipes a value in; the child must opt in (here, `nu --stdin`).
# 'hello' | aux-run ['nu' '--stdin' '-c' '$in | str trim']  # see aux-run --help

# ============================================================
# --- 3. time a step without losing its value
# ============================================================
# aux-time wraps a closure and returns {ms, result}: the timing AND the value.
# Use it instead of a Windows Stopwatch.
# aux-time { cargo test --quiet }
let timed = (aux-time { 1..1000 | each { |i| $i * 2 } | length })
print ($timed | select ms result)   # {ms: 2, result: 1000}

# ============================================================
# --- 4. run a PowerShell script
# ============================================================
# aux-ps resolves the interpreter itself (System32 or a real pwsh), never a
# bare `powershell` that PATH could shadow, and returns
# {script, exit, ok, stdout, stderr, duration_ms, timed_out}.
# aux-ps 'scripts/check.ps1'
# aux-ps 'scripts/check.ps1' --timeout 120
let script = ($env.TEMP | path join 'snippet-demo.ps1')
[
  'param([switch]$Verify)'
  "if ($Verify) { Write-Output 'verify on' } else { Write-Output 'verify off' }"
] | str join (char nl) | save -f $script
print (aux-ps $script | select exit ok stdout)

# ============================================================
# --- 5. the `--` rule for dash-prefixed script arguments
# ============================================================
# A dash-prefixed argument belongs to the SCRIPT, so put Nushell's `--` before
# it. Without `--`, Nushell reads `-Verify` as a flag of aux-ps itself and
# fails with "doesn't have flag -Verify".
# aux-ps <script.ps1> -- -Verify
# aux-ps <script.ps1> -- -Config Release -Verbose
print (aux-ps $script -- -Verify | select exit ok stdout)
rm $script

# ============================================================
# --- 6. where the child runs, and with what environment
# ============================================================
# --cwd changes the child's directory only; the caller's PWD is unchanged.
# --envs is a record merged over the inherited environment for the child only.
# (It is --envs, plural: --env collides with Nushell's $env builtin.)
# aux-run ['git' 'status' '--short'] --cwd <repo>
# aux-run ['nu' '-c' 'print $env.MODE'] --envs {MODE: 'release'}

# Notes:
# - duration_ms is wall-clock (date now), not monotonic, so a clock step can
#   make it short, long or negative. Never use it as a deadline or benchmark.
# - A command that cannot be found raises; a command that runs and fails does
#   not. Branch on `ok`/`exit`, never on "did it throw".
