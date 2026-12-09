#!/usr/bin/env nu

use _assert.nu *
use ../utilities/catalog.nu *

let catalog = (aux-catalog)
assert-true (($catalog | length) >= 20) "catalog size"
assert-equal ($catalog | get 0.command) "aux-hello" "first command"

let found = (aux-find-command "screenshot")
assert-true (($found | length) >= 1) "found screenshot"
assert-equal ($found | get 0.command) "aux-window-screenshot" "screenshot command"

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
