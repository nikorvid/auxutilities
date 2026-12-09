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
    | where { |f| $f.check in ['row' 'duplicate' 'bijection'] }
    | where { |f| ($f.command? | default '') not-in $pending_row })
assert-equal $structural [] "live catalogue has no structural problems"

let own = ['aux-catalog' 'aux-find-command']
let own_drift = ($findings | where { |f| ($f.command? | default '') in $own })
assert-equal $own_drift [] "catalog module commands are fully in sync"

# --- 2. A deliberately mutated copy must be reported ------------------------

let here = ($env.FILE_PWD | path dirname)
let dir = ($env.TEMP | path join 'auxutilities-catalog-check-test')
if ($dir | path exists) { rm -r $dir }
mkdir ($dir | path join 'utilities')

for name in ['catalog.nu' 'internal.nu' 'catalog-check.nu'] {
    cp ($here | path join 'utilities' $name) ($dir | path join 'utilities' $name)
}

# Three mutations, one per normalisation rule:
#   aux-grep        drop `--all`            (flag set)
#   aux-wait-for-port change int -> string  (type)
#   aux-asset-lint  change 4096 -> 8192     (default)
let rows = [
    '| Command | Module | Signature | Description |'
    '| --- | --- | --- | --- |'
    '| `aux-grep` | `m.nu` | `[pattern: string, path?: string, --ext: list<string> = [], --ignore-case, --max-kb: int = 2048]` | mutated flag |'
    '| `aux-grep-count` | `m.nu` | `[pattern: string, path?: string, --ext: list<string> = [], --ignore-case, --max-kb: int = 2048, --all]` | x |'
    '| `aux-file-excerpt` | `m.nu` | `[path: string, --line: int, --pattern: string, --context: int = 2]` | x |'
    '| `aux-port-check` | `m.nu` | `[port: int]` | x |'
    '| `aux-wait-for-port` | `m.nu` | `[port: int, --timeout: string = 30, --interval: int = 250]` | mutated type |'
    '| `aux-asset-lint` | `m.nu` | `[dir?: string, --max-kb: int = 8192]` | mutated default |'
    '| `aux-catalog-check` | `m.nu` | `[--no-fail]` | x |'
] | str join "\n"
$rows | save --raw --force ($dir | path join 'INDEX.md')

# Load only the three modules the mutated rows describe, plus the copy of the
# checker. That keeps the fixture independent of the rest of the aggregator.
let out = ($dir | path join 'findings.json')
let script = ($dir | path join 'run.nu')
[
    $"use '($here | path join 'utilities' 'search.nu')' *"
    $"use '($here | path join 'utilities' 'port.nu')' *"
    $"use '($here | path join 'utilities' 'asset.nu')' *"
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

rm -r $dir
print $"catalog check ok: ($findings | length) live findings from pending INDEX rows, ($reported | length) in the mutated copy"
