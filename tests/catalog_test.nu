#!/usr/bin/env nu

use _assert.nu *
use ../utilities/catalog.nu *

let catalog = (aux-catalog)
assert-true (($catalog | length) >= 20) "catalog size"
assert-equal (($catalog | where command == 'aux-grep' | length)) 1 "aux-grep catalogued"

let found = (aux-find-command "screenshot")
assert-true (($found | length) >= 1) "found screenshot"
assert-equal ($found | get 0.command) "aux-window-screenshot" "screenshot command"

# --- intent queries: the words an agent actually types ----------------------
# Each case asserts the intent surfaces a relevant command and does not drag in
# an unrelated one. `port`/`report` is the word-boundary regression: `port`
# must not match "Report whether" and `report` must still find the tool check.
let cases = [
    {query: "kill", want: "aux-process-stop-name", reject: "aux-port-check"}
    {query: "close", want: "aux-process-stop-tree", reject: "aux-git-log"}
    {query: "restart", want: "aux-process-stop-name", reject: "aux-semver-compare"}
    {query: "server", want: "aux-port-check", reject: "aux-git-log"}
    {query: "callers", want: "aux-grep", reject: "aux-tool-check"}
    {query: "references", want: "aux-file-excerpt", reject: "aux-asset-lint"}
    {query: "definition", want: "aux-grep", reject: "aux-shot-diff"}
    {query: "is the port up", want: "aux-wait-for-port", reject: "aux-tool-check"}
    {query: "image", want: "aux-window-screenshot", reject: "aux-log-parse"}
    {query: "port", want: "aux-port-check", reject: "aux-tool-check"}
    {query: "report", want: "aux-tool-check", reject: "aux-port-check"}
    {query: "screenshot", want: "aux-shot-diff", reject: "aux-menu-click"}
]

for case in $cases {
    let hits = (aux-find-command $case.query | get command)
    assert-true ($case.want in $hits) $"($case.query) surfaces ($case.want)"
    assert-true ($case.reject not-in $hits) $"($case.query) does not surface ($case.reject)"
}

# Exact command name wins outright: `aux-grep` is not a search for `grep`.
let exact = (aux-find-command "aux-grep" | get command)
assert-equal $exact ["aux-grep"] "exact name is exact"

# Intent results stay small and unique.
let server = (aux-find-command "server" | get command)
assert-equal (($server | length) == ($server | uniq | length)) true "intent rows are unique"
assert-true (($server | length) <= 4) "intent result stays small"

# Unknown words return nothing, and a result has the same shape as a row.
assert-equal (aux-find-command "qwertyuiop") [] "unknown query has no hits"
assert-equal (aux-find-command "eport") [] "substring is not a word match"
assert-equal ((aux-find-command "port" | first | columns | sort) == ($catalog | first | columns | sort)) true "find-command keeps the catalog row shape"

# --- a literal `|` in a description must not truncate it or eat its spaces ---
# INDEX.md is not writable from the test, so parse a throwaway copy.
let dir = ($env.TEMP | path join 'auxutilities-catalog-pipe-test')
if ($dir | path exists) { rm -r $dir }
mkdir ($dir | path join 'utilities')
let here = ($env.FILE_PWD | path dirname)
cp ($here | path join 'utilities' 'catalog.nu') ($dir | path join 'utilities' 'catalog.nu')
cp ($here | path join 'utilities' 'internal.nu') ($dir | path join 'utilities' 'internal.nu')
[
    '| `aux-alpha` | `m.nu` | `[a]` | one | two — end. |'
    '| `aux-beta` | `m.nu` | `[b]` | escaped \| pipe. |'
] | str join "\n" | save --raw --force ($dir | path join 'INDEX.md')

let script = ($dir | path join 'run.nu')
[
    $"use '($dir | path join 'utilities' 'catalog.nu')' *"
    'print (aux-catalog | to json)'
] | str join "\n" | save --raw --force $script
let out = (^$nu.current-exe $script | complete)
assert-equal $out.exit_code 0 "throwaway catalog parses"
let rows = ($out.stdout | from json)
assert-equal ($rows | get 0.description) "one | two — end." "pipe kept, spacing preserved"
assert-equal ($rows | get 1.description) "escaped | pipe." "escaped pipe unescaped"
rm -r $dir
