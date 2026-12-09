#!/usr/bin/env nu

use _assert.nu *
use ../utilities/project.nu *

# --- walk up from a nested directory ---

let root = (($env.TEMP | path join 'auxutilities-project-test') | path expand)
if ($root | path exists) { rm -r $root }
let nest = ($root | path join 'a' 'b' 'c')
mkdir $nest
'' | save --raw --force ($root | path join 'INDEX.md')
# Re-expand now that the tree exists: the runner's TEMP is an 8.3 short path
# (`RUNNER~1`), and `path expand` only canonicalises components that exist.
let root = ($root | path expand)

assert-equal (aux-project-root 'INDEX.md' $nest) $root "walks up to the marker"
assert-equal (aux-project-root 'INDEX.md' $root) $root "root is its own project"
assert-equal (aux-project-root 'nope.marker' $nest) null "missing marker returns null"

# --- tool check ---

let tools = (aux-tool-check --tools ["nu" "git"])
assert-equal ($tools | length) 2 "tool count"
assert-equal $tools.0.tool "nu" "first tool"
assert-true $tools.0.external "nu resolves to an executable"
assert-true (not ($tools.0.path | is-empty)) "nu path is reported"

# A missing tool must be reported, not raised — that is the whole point.
let missing = (aux-tool-check --tools ["definitely-not-a-tool-xyz"])
assert-equal $missing.0.found false "missing tool is not found"
assert-equal $missing.0.path "" "missing tool has an empty path"

# The default list contains tools that are absent on some machines.
let defaults = (aux-tool-check)
assert-true (($defaults | length) >= 5) "default list is populated"
assert-true (($defaults | all { |r| ($r.path | describe) == 'string' })) "every row has a string path"

rm -r $root
