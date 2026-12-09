#!/usr/bin/env nu

use _assert.nu *
use ../mod.nu *

# --- 1. The live catalogue passes the structural checks ---------------------
#
# `aux-catalog-check` is new, so its INDEX row is added by the integrator after
# this module lands. Signature findings for modules another wave is editing are
# real drift in INDEX, owned by that wave; this test asserts the checks this
# module owns and leaves no room for a structural regression.
let findings = (aux-catalog-check --no-fail)

let pending_row = ['aux-catalog-check']
let structural = ($findings
    | where { |f| $f.check in ['row' 'module' 'duplicate' 'bijection'] }
    | where { |f| ($f.command? | default '') not-in $pending_row })
assert-equal $structural [] "live catalogue has no structural problems"

let own = ['aux-catalog' 'aux-find-command']
let own_drift = ($findings | where { |f| ($f.command? | default '') in $own })
assert-equal $own_drift [] "catalog module commands are fully in sync"

# --- 2. A deliberately mutated copy must be reported ------------------------

let here = ($env.FILE_PWD | path dirname)
# The parentheses in the fixture path are deliberate: a raw `glob` reads them as
# a wax group and would silently find no modules, hiding duplicates.
let dir = ($env.TEMP | path join 'auxutilities-catalog-check-(x86)-test')
if ($dir | path exists) { rm -r $dir }
mkdir ($dir | path join 'utilities')

for name in ['catalog.nu' 'internal.nu' 'catalog-check.nu' 'search.nu' 'port.nu' 'asset.nu'] {
    cp ($here | path join 'utilities' $name) ($dir | path join 'utilities' $name)
}

# A second declaration of aux-grep, in the scratch port.nu only, so the
# duplicate scan has something to find inside the `(x86)` path. The real
# port.nu is loaded by the fixture script, so the live command is unchanged.
[
    (open --raw ($dir | path join 'utilities' 'port.nu'))
    ''
    '# Deliberate duplicate for the glob test.'
    'export def aux-grep [pattern: string] { $pattern }'
] | str join (char nl) | save --raw --force ($dir | path join 'utilities' 'port.nu')

# A live command whose default contains a comma inside single quotes: the
# parameter splitter must not treat that comma as a separator.
[
    '# Comma-default fixture.'
    r#'export def aux-comma-test [sep: string = ','] { $sep }'#
] | str join (char nl) | save --raw --force ($dir | path join 'utilities' 'comma.nu')

# Mutations, one per normalisation rule:
#   aux-grep        drop `--all`            (flag set)
#   aux-wait-for-port change int -> string  (type)
#   aux-asset-lint  change 4096 -> 8192     (default)
#   aux-grep-count  nonexistent module      (module path must exist)
#   aux-file-excerpt existing wrong module  (module must declare the command)
#   aux-comma-test  default `','`           (single-quoted comma must not split)
let rows = [
    '| Command | Module | Signature | Description |'
    '| --- | --- | --- | --- |'
    '| `aux-grep` | `utilities/search.nu` | `[pattern: string, path?: string, --ext: list<string> = [], --ignore-case, --max-kb: int = 2048]` | mutated flag |'
    '| `aux-grep-count` | `utilities/WRONG_MODULE.nu` | `[pattern: string, path?: string, --ext: list<string> = [], --ignore-case, --max-kb: int = 2048, --all]` | wrong module |'
    '| `aux-file-excerpt` | `utilities/asset.nu` | `[path: string, --line: int, --pattern: string, --context: int = 2, --max-kb: int = 2048]` | wrong declaring module |'
    '| `aux-port-check` | `utilities/port.nu` | `[port: int]` | x |'
    '| `aux-wait-for-port` | `utilities/port.nu` | `[port: int, --timeout: string = 30, --interval: int = 250]` | mutated type |'
    '| `aux-asset-lint` | `utilities/asset.nu` | `[dir?: string, --max-kb: int = 8192]` | mutated default |'
    "| `aux-comma-test` | `utilities/comma.nu` | `[sep: string = ',']` | comma default |"
    '| `aux-catalog-check` | `utilities/catalog-check.nu` | `[--no-fail]` | x |'
] | str join "\n"
$rows | save --raw --force ($dir | path join 'INDEX.md')

# Load only the modules the mutated rows describe, plus the copy of the
# checker. That keeps the fixture independent of the rest of the aggregator.
let out = ($dir | path join 'findings.json')
let script = ($dir | path join 'run.nu')
[
    $"use '($here | path join 'utilities' 'search.nu')' *"
    $"use '($here | path join 'utilities' 'port.nu')' *"
    $"use '($here | path join 'utilities' 'asset.nu')' *"
    $"use '($dir | path join 'utilities' 'comma.nu')' *"
    $"use '($dir | path join 'utilities' 'catalog-check.nu')' *"
    $"aux-catalog-check --no-fail | to json | save --raw --force '($out)'"
    'aux-catalog-check'
] | str join "\n" | save --raw --force $script

let result = (^$nu.current-exe --no-config-file $script | complete)
assert-true ($result.exit_code != 0) "a mutated catalogue raises without --no-fail"

let reported = (open --raw $out | from json)
for name in ['aux-grep' 'aux-wait-for-port' 'aux-asset-lint'] {
    let hit = ($reported | where { |f| ($f.command? | default '') == $name and $f.check == 'signature' })
    assert-equal ($hit | length) 1 $"mutation in ($name) is reported"
    assert-true (($hit | get 0).expected != ($hit | get 0).actual) $"($name) finding carries both signatures"
}

# The module cell is verified in both directions: the path must exist, and the
# file it names must declare the command.
let module_hits = ($reported
    | where { |f| $f.check == 'module' }
    | where { |f| $f.command in ['aux-grep-count' 'aux-file-excerpt'] })
assert-equal ($module_hits | length) 2 "wrong module paths are reported"
assert-true ((($module_hits | where command == 'aux-grep-count' | get 0).detail) | str contains 'not found') "a missing module file is reported as not found"
assert-true ((($module_hits | where command == 'aux-file-excerpt' | get 0).detail) | str contains 'does not declare') "an existing module that does not declare the command is reported"

# The duplicate scan must still see the scratch modules under a path containing
# `(x86)`: a raw glob reads that as a group and returns nothing.
let duplicate_hits = ($reported | where { |f| $f.check == 'duplicate' and $f.command == 'aux-grep' })
assert-equal ($duplicate_hits | length) 1 "a duplicate is found in a (x86) path"

# A single-quoted comma default must survive parameter splitting and compare
# clean against the live signature.
let comma_hits = ($reported | where { |f| ($f.command? | default '') == 'aux-comma-test' })
assert-equal $comma_hits [] "a single-quoted comma default compares clean"

rm -r $dir
print $"catalog check ok: ($findings | length) live findings from pending INDEX rows, ($reported | length) in the mutated copy"
