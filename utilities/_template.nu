# TEMPLATE — copy this file to `utilities/<group>.nu` and adapt it.
#
# A module is a *group* of related commands, not one command per file. Name the
# file for the group (`search.nu`, `win32.nu`), keep the module comment at the
# top, and leave private helpers unprefixed below the exported commands.
#
# After copying:
#   1. add `export use <group>.nu *` to utilities/mod.nu
#   2. add tests/<group>_test.nu — a hyphen in the module name becomes an
#      underscore (`dev-env.nu` -> `tests/dev_env_test.nu`)
#   3. add one INDEX.md row per exported command, like the row below
#   4. run `nu tests/run-tests.nu` (or just your own test while iterating)
#
# INDEX row format — one per command, in the command table:
#   | `aux-example` | `utilities/group.nu` | `[value: string = "hi", --loud]` | One line, no pipe. |
#
# The signature cell is the command's own `[...]` parameter list, backticked.
# It must not contain a `|`: the table splits on pipes. Defaults are written
# with `=`, switches as `--flag` with no type.
#
# Test skeleton — save as tests/group_test.nu:
#   #!/usr/bin/env nu
#
#   use _assert.nu *
#   use ../utilities/group.nu *
#
#   assert-equal (aux-example "x") "Hello, x!" "aux-example greets"
#
# Only `export def` is public; a private `def` stays inside the module.

# A command in the group.
#
# # Parameters
# - `value`: who or what to greet
# - `--loud`: upper-case the result
#
# # Example
# > aux-example "world"
# Hello, world!
export def aux-example [
  value: string = "world"  # who to greet
  --loud                   # upper-case the result
] {
  let greeting = $"Hello, ($value)!"
  if $loud { $greeting | str uppercase } else { $greeting }
}

# A second command in the same module, so the group shape is obvious.
#
# # Example
# > aux-example-count ["a" "b"]
# 2
export def aux-example-count [items: list<string>] {
  $items | length
}
