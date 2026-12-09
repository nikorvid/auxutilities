#!/usr/bin/env nu

use _assert.nu *
use ../utilities/port.nu *
use ../utilities/internal.nu [ps-exe win-exe parse-socket-table]

# A TCP listener this test owns, so "a port listens" is not a fact about the
# host. PowerShell binds loopback:0, reports the chosen port + its pid through a
# JSON file, then sleeps until the test kills it.

let listener_ps = r#'$t = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
$t.Start()
$a = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Any, 0)
$a.Start()
$u = [Net.Sockets.UdpClient]::new([Net.IPEndPoint]::new([Net.IPAddress]::Loopback, 0))
@{ port = $t.LocalEndpoint.Port; any = $a.LocalEndpoint.Port; udp = $u.Client.LocalEndPoint.Port; pid = $PID } | ConvertTo-Json -Compress | Set-Content -Encoding ASCII -Path $env:AUX_PORT_FILE
Start-Sleep -Seconds 120
'#

let ps_exe = (ps-exe)
let taskkill = (win-exe 'taskkill.exe')
let port_file = ($env.TEMP | path join 'auxutilities-port-test.json')
if ($port_file | path exists) { rm -f $port_file }

let pss = $listener_ps
let job_id = (job spawn --auto-kill {
    with-env { AUX_PORT_FILE: $port_file } {
        ^$ps_exe -NoProfile -ExecutionPolicy Bypass -Command $pss | complete | ignore
    }
})

# Wait (bounded) for the listener to report its port.
mut info: any = null
let bind_deadline = ((date now) + 15sec)
while ($info == null) and ((date now) < $bind_deadline) {
    if ($port_file | path exists) {
        let text = (open --raw $port_file | str trim)
        if not ($text | is-empty) { $info = ($text | from json) }
    }
    if $info == null { sleep 100ms }
}

if $info == null {
    do -i { job kill $job_id }
    if ($port_file | path exists) { rm -f $port_file }
    error make { msg: 'test TCP listener did not start within 15s' }
}

# netstat can lag Start() by a few ms; poll rather than race.
mut live = (aux-port-check $info.port)
let settle_deadline = ((date now) + 5sec)
while (not $live.listening) and ((date now) < $settle_deadline) {
    sleep 100ms
    $live = (aux-port-check $info.port)
}

# Pick a port that is actually free right now instead of hardcoding one.
mut free_port: any = null
mut tries = 0
while ($free_port == null) and ($tries < 50) {
    let candidate = (random int 49152..65535)
    if ($candidate != $info.port) and (not (aux-port-check $candidate).listening) {
        $free_port = $candidate
    }
    $tries += 1
}
if $free_port == null {
    ^$taskkill /PID $info.pid /F | complete | ignore
    do -i { job kill $job_id }
    if ($port_file | path exists) { rm -f $port_file }
    error make { msg: 'could not find a free high port in 50 attempts' }
}

# Immutable snapshots: a closure cannot capture a `mut` variable.
let bound_port = $info.port
let bound_any = $info.any
let bound_udp = $info.udp
let bound_pid = $info.pid
let live_snapshot = $live
let free_snapshot = $free_port

# Run assertions in a closure so teardown happens even when one raises.
let failure = (try {
    do {
        assert-equal $live_snapshot.listening true "own listener is seen as listening"
        assert-equal $live_snapshot.protocol 'TCP' "own listener is TCP"
        assert-equal $live_snapshot.port $bound_port "port echoes the bound port"
        assert-equal $live_snapshot.pid $bound_pid "owner pid resolves"
        let owner = (ps | where pid == $bound_pid | get 0.name)
        assert-equal $live_snapshot.process $owner "process name resolves"
        assert-equal $live_snapshot.address '127.0.0.1' "loopback address is exact"

        let waited = (aux-wait-for-port $bound_port --timeout 2)
        assert-equal $waited.listening true "wait sees the listener"
        assert-equal $waited.pid $bound_pid "wait keeps the owner"

        # The same listener bound to 0.0.0.0 is still a listener: netstat shows
        # the wildcard address, not loopback.
        let any = (aux-port-check $bound_any)
        assert-equal $any.listening true "a wildcard-bound listener is seen"
        assert-equal $any.address '0.0.0.0' "wildcard address is exact"
        assert-equal $any.pid $bound_pid "wildcard listener keeps the owner"
        assert-equal $any.protocol 'TCP' "wildcard listener is TCP"

        # A UDP socket is a listener even though it has no TCP-style state.
        let udp = (aux-port-check $bound_udp)
        assert-equal $udp.listening true "a UDP-only socket is seen as listening"
        assert-equal $udp.protocol 'UDP' "UDP protocol is reported"
        assert-equal $udp.address '127.0.0.1' "UDP bound to loopback reports loopback"
        assert-equal $udp.pid $bound_pid "UDP socket keeps the owner"
        assert-equal (aux-wait-for-port $bound_udp --timeout 2).listening true "wait sees a UDP socket"

        let a = (aux-port-check $bound_port)
        let b = (aux-port-check $bound_port)
        assert-equal $a $b "repeated checks agree on the owner"

        let free = (aux-port-check $free_snapshot)
        assert-equal $free.listening false "chosen free port is free"
        assert-equal $free.port $free_snapshot "free port echoes the port"
        assert-equal $free.pid null "free port has no owner"
        assert-equal $free.process null "free port has no process"
        assert-equal $free.protocol null "free port has no protocol"
        assert-equal $free.address null "free port has no address"

        assert-raises { aux-wait-for-port $free_snapshot --timeout 1 --interval 100 } --match 'was not listening'
    }
    null
} catch { |err| ($err.msg? | default 'assertion failed') })

# Teardown: kill the listener process, the job, and the report file.
^$taskkill /PID $info.pid /F | complete | ignore
do -i { job kill $job_id }
if ($port_file | path exists) { rm -f $port_file }

# The port must actually be gone, with no stray process holding it.
mut gone = (aux-port-check $info.port)
let gone_deadline = ((date now) + 5sec)
while $gone.listening and ((date now) < $gone_deadline) {
    sleep 100ms
    $gone = (aux-port-check $info.port)
}
assert-equal $gone.listening false "listener is gone after teardown"

if not ($failure | is-empty) {
    error make { msg: $failure }
}

# --- validation (pure, no host state) ---

assert-raises { aux-port-check 70000 } --match '0\.\.65535'
assert-raises { aux-port-check -1 } --match '0\.\.65535'
assert-raises { aux-wait-for-port $free_snapshot --timeout -1 } --match 'timeout must be >= 0'
assert-raises { aux-wait-for-port $free_snapshot --interval 0 } --match 'interval must be >= 1'

# --- parse-socket-table: the guard and the positional parse (pure, no host) ---
#
# The empty-table guard is the half of `aux-port-check` that a missing-netstat
# test cannot reach: the tool ran and exited 0, but produced nothing usable. It
# must raise rather than return `[]`, which would make every port look free.

assert-raises { parse-socket-table '' } --match 'refusing to report ports as free'
assert-raises { parse-socket-table "   \n\n\t\n" } --match 'no parseable sockets'
# A header-only table is the realistic shape: the tool worked, the parse missed.
assert-raises {
    parse-socket-table "Aktive Verbindungen\n\n  Proto  Lokale Adresse  Remoteadresse  Status  PID"
} --match 'no parseable sockets'
# Rows with no numeric pid are dropped; if that is every row, it still raises.
assert-raises { parse-socket-table "garbage line\nanother one" } --match 'no parseable sockets'

# The state word is translated and can contain a space (`À L'ÉCOUTE`), which
# shifts a field index for anything counting columns from the left. The pid is
# still last, so the parse holds.
let french = "  TCP    0.0.0.0:135    0.0.0.0:0    À L'ÉCOUTE    1556"
let french_row = (parse-socket-table $french | first)
assert-equal $french_row.proto 'TCP'
assert-equal $french_row.local '0.0.0.0:135'
assert-equal $french_row.foreign '0.0.0.0:0'
assert-equal $french_row.pid 1556

# IPv6 keeps its colon groups; the pid still parses.
let v6_row = (parse-socket-table "  TCP    [::]:445    [::]:0    LISTENING    4" | first)
assert-equal $v6_row.local '[::]:445'
assert-equal $v6_row.pid 4

# A UDP row has no state column at all: four fields, pid last.
let udp_row = (parse-socket-table "  UDP    0.0.0.0:1900    *:*    8812" | first)
assert-equal $udp_row.proto 'UDP'
assert-equal $udp_row.pid 8812

# One unparseable line does not take the good rows with it.
let mixed = (parse-socket-table "  TCP    0.0.0.0:80    0.0.0.0:0    LISTENING    4\nnot a row")
assert-equal ($mixed | length) 1 "junk rows are dropped, not fatal"

# A broken netstat must never look like a free port. Point SystemRoot at an
# empty directory so win-exe cannot resolve netstat.exe: both commands have to
# surface the tool failure, and wait must not turn it into "never opened".
let fake_root = ($env.TEMP | path join 'auxutilities-port-fakeroot')
if ($fake_root | path exists) { rm -rf $fake_root }
mkdir $fake_root
let broken_check = (try {
    with-env { SystemRoot: $fake_root } { aux-port-check $bound_port } | to nuon
  } catch { |err| $err.msg })
assert-true ($broken_check =~ 'netstat') "a broken netstat raises instead of reporting the port free"
assert-true ($broken_check =~ 'not found') "the failure names the missing tool"

let broken_wait = (try {
    with-env { SystemRoot: $fake_root } { aux-wait-for-port $bound_port --timeout 1 } | to nuon
  } catch { |err| $err.msg })
assert-true ($broken_wait =~ 'netstat') "wait surfaces a broken netstat, not a timeout"
assert-true (not ($broken_wait =~ 'was not listening')) "wait does not mistake a tool failure for a closed port"
rm -rf $fake_root
