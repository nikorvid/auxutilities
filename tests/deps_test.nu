#!/usr/bin/env nu

use _assert.nu *
use ../utilities/deps.nu *

# --- shape ---

let result = (aux-deps-check)
assert-true ((($result | describe) | str starts-with 'record')) "the check returns a record"
assert-equal (($result | columns | sort)) [install_hints missing nushell ready tools] "top-level keys"

let expected_tools = ['git' 'magick' 'netstat' 'powershell' 'taskkill']
assert-equal (($result.tools | get name | sort)) ($expected_tools | sort) "tool list matches the real call sites"
assert-equal (($result.tools.0 | columns | sort)) [core found name path used_by] "tool row keys"

# found and path always agree; an absent tool carries null, never "".
assert-equal (($result.tools | where { |t| $t.found } | all { |t| $t.path != null })) true "found tools have a path"
assert-equal (($result.tools | where { |t| not $t.found } | all { |t| $t.path == null })) true "absent tools have a null path"

# Every tool names the commands that need it, and those are aux- commands.
assert-equal (($result.tools | all { |t| ($t.used_by | length) > 0 })) true "every tool names its callers"
assert-equal (($result.tools | get used_by | flatten | where { |name| not ($name | str starts-with 'aux-') })) [] "used_by names aux- commands"

# --- Nushell version floor ---

assert-equal (($result.nushell | columns | sort)) [meets_min minimum version] "nushell record keys"
assert-equal $result.nushell.minimum '0.106' "declared minimum is 0.106"
assert-equal $result.nushell.version ((version).version) "reports the running version"
assert-equal $result.nushell.meets_min true "this machine meets the floor"

# Numeric comparison, not lexicographic: "0.99" sorts above "0.106" as text.
assert-true (((aux-semver-compare '0.99' '0.106') == -1)) "0.99 is older than 0.106"
assert-equal (aux-semver-compare '1.0' '0.117') 1 "1.0 is newer than 0.117"
assert-equal (aux-semver-compare '0.106' '0.106.0') 0 "trailing .0 does not change the version"
assert-equal (aux-semver-compare '0.117.1' '0.106') 1 "the running version clears the floor"

# --- ready is consistent with missing and the version floor ---

assert-equal $result.ready (($result.missing | is-empty) and $result.nushell.meets_min) "ready means no missing core tool and a supported Nushell"
let absent_core = ($result.tools | where { |t| $t.core and (not $t.found) } | get name)
assert-equal (($result.missing | sort)) ($absent_core | sort) "missing is exactly the absent core tools"

# The hints report only covers tools that are actually absent.
let absent = ($result.tools | where { |t| not $t.found } | get name)
assert-equal (($result.install_hints | columns | sort)) (($absent | where { |n| $n in ['git' 'powershell' 'magick'] }) | sort) "hints only for absent tools"

# --- an absent tool is a row, not a raise ---

# Hide PATH and point SystemRoot somewhere empty: git/magick (PATH) and
# powershell/netstat/taskkill (System32) all disappear at once, so every
# resolver's failure path runs. The report must still be a record.
let hidden = (with-env { PATH: [] SystemRoot: 'C:\definitely-not-a-windows-root' } {
    aux-deps-check
  })

assert-true ((($hidden | describe) | str starts-with 'record')) "a host with no tools still returns a record"
assert-equal (($hidden.tools | length)) ($expected_tools | length) "absent tools are still rows"
assert-equal (($hidden.tools | where { |t| $t.found } | length)) 0 "nothing resolves on the empty host"
assert-equal (($hidden.tools | where { |t| $t.path != null } | length)) 0 "no absent row lies about a path"
if ($nu.os-info.name) == 'windows' {
    assert-equal (($hidden.missing | sort)) (($expected_tools | where { |n| $n != 'magick' }) | sort) "every core tool for Windows is missing"
}
assert-equal $hidden.ready false "ready is false when core tools are missing"
assert-true (('git' in ($hidden.install_hints | columns))) "a missing git still yields its hint"
assert-true (('magick' in ($hidden.install_hints | columns))) "a missing optional tool still yields its hint"
