#!/usr/bin/env nu

use _assert.nu *
use ../utilities/port.nu *

# --- a port nothing is using ---

let free = (aux-port-check 65123)
assert-equal $free.listening false "65123 is free"
assert-equal $free.pid null "free port has no owner"
assert-equal $free.port 65123 "free port echoes the port"

# --- a port Windows itself always listens on ---

let probes = ([135 445 5040] | each { |p| aux-port-check $p })
assert-true (($probes | where listening | length) > 0) "a Windows service port listens"

let live = ($probes | where listening | first)
assert-true ($live.pid > 0) "listening port has an owner pid"
assert-true ($live.process != null) "listening port resolves a process name"
assert-true (($live.protocol in [TCP UDP])) "listening port reports a protocol"

# --- waiting ---

let waited = (aux-wait-for-port $live.port --timeout 2)
assert-equal $waited.listening true "wait returns at once for a live port"

let timed_out = (try { aux-wait-for-port 65123 --timeout 1 --interval 100; 'no-error' } catch { 'raised' })
assert-equal $timed_out "raised" "wait raises when the port never opens"

# --- validation ---

assert-raises { aux-port-check 70000 } --match '0\.\.65535'
assert-raises { aux-port-check -1 } --match '0\.\.65535'
assert-raises { aux-wait-for-port 65123 --timeout -1 } --match 'timeout must be >= 0'
assert-raises { aux-wait-for-port 65123 --interval 0 } --match 'interval must be >= 1'

# --- determinism and address shape ---

let a = (aux-port-check $live.port)
let b = (aux-port-check $live.port)
assert-equal $a $b "repeated checks agree on the owner"

assert-true ($live.address != null) "listening port reports a bound address"
assert-true (not ($live.address | str ends-with $":($live.port)")) "address has the port stripped"
if not ($live.address | str starts-with '[') {
    assert-true (not ($live.address | str contains ':')) "an IPv4 listener yields a bare dotted address"
}
