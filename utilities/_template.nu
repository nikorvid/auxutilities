# TEMPLATE — copy this file to `utilities/<group>.nu` and adapt it.
#
# A module is a *group* of related commands, not one command per file. Name the
# file for the group (`search.nu`, `win32.nu`), keep the module comment at the
# top, and leave private helpers unprefixed below the exported commands.
#
# The copyable files live in templates/ — do not duplicate them here. Code
# starters carry `.tmpl` so the checkers skip them until they are copied and
# renamed; they contain placeholder imports and names that must not resolve.
#   templates/module.nu.tmpl    the full group-module starter (this file is the
#                               trimmed version already in the live tree)
#   templates/check-command.nu.tmpl  a validation command: findings as data,
#                               --fail gate, skipped rows, documented limits
#   templates/test.nu.tmpl      the test skeleton
#   templates/index-row.md      the INDEX row shape and signature-cell rules
#   templates/doc-section.md.tmpl  the AGENTS.md section shape
#   templates/WALKTHROUGH.md    the full ordered procedure
#   templates/README.md         which template for what, and why `.tmpl`
#
# After copying:
#   1. add `export use <group>.nu *` to utilities/mod.nu — without it the file
#      is not loaded and the command is not visible to users or the suite
#   2. copy templates/test.nu.tmpl to tests/<group>_test.nu (drop `.tmpl`) — a
#      hyphen in the module name becomes an underscore (`dev-env.nu` ->
#      `tests/dev_env_test.nu`); the import must be
#      `use ../utilities/<group>.nu *` (relative to tests/, not the aggregator
#      `../mod.nu`)
#   3. add one INDEX.md row per exported command (see templates/index-row.md)
#      and run `aux-catalog-check`
#   4. run `aux-nu-check` on the module and test, then `nu tests/run-tests.nu`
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
