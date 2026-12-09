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
# A validation command additionally needs the findings + `--fail` section near
# the end; a one-sided test passes a checker that never reports anything.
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

        # --- validation command: findings AND the gate ---------------------
        #
        # Skip this unless the group is a checker (templates/check-command.nu).
        # A checker is not proven by "it ran": assert the finding list as data,
        # then assert that --fail turns the same input into a one-line raise.
        # Assert the skip path too: a missing/unreadable input must come back
        # as a `kind == 'skipped'` row and must not fail the gate. A checker
        # that raises for both, or silently drops the input, passes a test that
        # only looks at the finding.
        #
        # let dirty = ($fixture | path join 'dirty.txt')
        # ['clean' 'bad  '] | str join (char nl) | save -f $dirty
        # let absent = ($fixture | path join 'missing.txt')
        # let findings = (REPLACE_CHECK [$dirty])
        # assert-equal ($findings | where kind == 'finding' | select line message) [
        #     {line: 2, message: 'trailing whitespace'}
        # ] "the checker reports the offending line"
        # assert-equal ($findings | where kind == 'skipped') [] "the fixture was read"
        # assert-raises { REPLACE_CHECK [$dirty] --fail } --match 'finding' "the gate raises"
        #
        # let skipped = (REPLACE_CHECK [$absent])
        # assert-equal ($skipped | get kind) ['skipped'] "a missing input is a skipped row"
        # assert-equal ($skipped | get line) [null] "no line was inspected"
        # assert-equal (REPLACE_CHECK [$absent] --fail | get kind) ['skipped'] "skips do not fail the gate"

        null
    } catch { |err|
        ($err.msg? | default "assertion failed")
    })

rm -rf $fixture
assert-equal ($fixture | path exists) false "fixture is cleaned up"

if not ($failure | is-empty) {
    error make { msg: $failure }
}
