#!/usr/bin/env nu

# TEMPLATE — copy this file to `tests/<group>_test.nu` and adapt it.
#
# The filename must mirror the module: a hyphen becomes an underscore, so
# `utilities/dev-env.nu` is tested by `tests/dev_env_test.nu`. This is enforced
# by tests/invariants_test.nu.
#
# The module import and the first assertion deliberately name `REPLACE_ME`, so
# this file does NOT run until you replace them. That is intended: a green run
# must mean your module and command were exercised, never the example.
# The import is relative to the test file: `tests/../utilities/<group>.nu`.
# Use the module path, not `../mod.nu` — the aggregator resolves even when the
# module is unregistered. (`use _assert.nu *` only resolves after the copy,
# since the helper lives in tests/.)

use _assert.nu *
use ../utilities/REPLACE_ME.nu *

# --- exact value -----------------------------------------------------------

# assert-equal is strict: it compares types as well as values.
assert-equal (REPLACE_ME "world") "REPLACE_ME" "REPLACE_ME returns the documented value"

# --- raises, with a reason -------------------------------------------------

# Replace this demo with a call that must fail, and always pass --match.
# Without it the test only proves *something* failed, so a typo that raises
# for the wrong reason still passes.
assert-raises { error make { msg: "group: boom" } } --match 'boom' "a failure carries its reason"

# --- fixture under $env.TEMP ----------------------------------------------

# Never write fixtures into the repository. Build a unique directory under
# $env.TEMP and remove it even when an assertion raises.
let fixture = ($env.TEMP | path join $"auxutilities-example-($nu.pid)-(random int)")
mkdir $fixture

let failure = (try {
        let target = ($fixture | path join 'sample.txt')
        "hello" | save -f $target

        assert-equal (open --raw $target | str trim) "hello" "fixture is readable"
        assert-equal ($fixture | path exists) true "fixture directory exists"
        null
    } catch { |err|
        ($err.msg? | default "assertion failed")
    })

rm -rf $fixture
assert-equal ($fixture | path exists) false "fixture is cleaned up"

if not ($failure | is-empty) {
    error make { msg: $failure }
}
