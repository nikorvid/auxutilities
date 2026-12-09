#!/usr/bin/env nu

# Demonstrates process inspection and port checks against a fixture this script
# starts itself: aux-process-find, aux-process-children, aux-process-tree,
# aux-webview-children, aux-process-stop-name, aux-process-stop-tree,
# aux-port-check and aux-wait-for-port. Stop commands run with --dry-run only.
# README: 03-process-port.nu — inspect a self-hosted process and its owned port.
# Parse-time form of `$env.FILE_PWD`, so the example runs from any directory.
const here = (path self | path dirname)
const repo = ($here | path dirname)
use ($repo | path join 'mod.nu') *

let root = ($env.TEMP | path join $"aux-example-proc-(random uuid)" | path expand)
mkdir $root
let port_file = ($root | path join 'port.txt')
let stop_file = ($root | path join 'stop.txt')
let script = ($root | path join 'listen.ps1')

# A loopback listener on an OS-chosen port, held until this script drops a stop
# file. Nothing here relies on a real service or a fixed port.
let ps = (r#'$ErrorActionPreference = 'Stop'
$l = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
$l.Start()
Set-Content -Path '__PORT__' -Value $l.LocalEndpoint.Port
while (-not (Test-Path '__STOP__')) { Start-Sleep -Milliseconds 100 }
$l.Stop()
'#
  | str replace '__PORT__' $port_file
  | str replace '__STOP__' $stop_file)
$ps | save -f $script

let job_id = (job spawn { ^powershell -NoProfile -ExecutionPolicy Bypass -File $script })

mut port = 0
for _ in 0..<50 {
  if ($port_file | path exists) {
    let raw = (open --raw $port_file | str trim)
    if $raw =~ '^\d+$' { $port = ($raw | into int); break }
  }
  sleep 100ms
}
if $port == 0 { error make { msg: 'fixture listener did not start' } }

print '== aux-process-find: locate the fixture by command line =='
let found = (aux-process-find 'powershell' --cmdline 'listen.ps1')
$found | select pid ppid name cmdline | print
let fixture_pid = ($found | get 0.pid)

print "== aux-process-children: children of this Nushell process ($nu.pid) =="
aux-process-children $nu.pid | print

print '== aux-process-tree: all descendants of this Nushell process =='
aux-process-tree $nu.pid | print

print '== aux-webview-children: WebView2 count under this process (expected 0) =='
aux-webview-children $nu.pid | print

print '== aux-port-check: the listener this example owns =='
let record = (aux-port-check $port)
$record | print

print '== aux-wait-for-port: same record once the port is up (already up) =='
aux-wait-for-port $port --timeout 5 --interval 50 | print

print '== aux-process-stop-name --dry-run: nothing matches the fixture name =='
aux-process-stop-name 'auxutilities-example-no-such-process' --dry-run | print

print '== aux-process-stop-tree --dry-run: plan for the fixture only, nothing stopped =='
(aux-process-stop-tree $fixture_pid --dry-run) | to nuon | print

# Clean up: ask the fixture to exit, then wait for its port to close.
'stop' | save -f $stop_file
for _ in 0..<50 {
  if not (aux-port-check $port).listening { break }
  sleep 100ms
}
rm -rf $root
