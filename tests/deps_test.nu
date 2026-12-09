#!/usr/bin/env nu

use _assert.nu *
use ../utilities/deps.nu *

let result = (aux-deps-check)
let columns = ($result | columns)

assert-true ("ready" in $columns) "result has ready"
assert-true ("missing_commands" in $columns) "result has missing_commands"
assert-true ("install_hint" in $columns) "result has install_hint"
assert-true ($result.install_hint | str contains "Microsoft.Coreutils") "install hint"
