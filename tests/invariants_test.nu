#!/usr/bin/env nu

use _assert.nu *
use ../mod.nu *

# Paths used by the local checks below.
let here = ($env.FILE_PWD)
let repo = ($here | path dirname)
let utils = ($repo | path join 'utilities')

# 2. Every module that exports a command is registered in the aggregator, and
# has a test file. A hyphen in the module name becomes an underscore:
# `dev-env.nu` -> `tests/dev_env_test.nu`.
let module_files = (glob ($utils | path join '*.nu' | str replace --all '\' '/')
    | where { |p| ($p | path parse).stem not-in ['mod' 'internal' '_template'] })

let aggregator = (open --raw ($utils | path join 'mod.nu'))

let declared = ($module_files | each { |file|
    let stem = (($file | path parse).stem)
    let commands = (open --raw $file
        | lines
        | where { |line| $line | str starts-with 'export def ' }
        | each { |line| $line | str replace --regex '^export def ([^\s\[]+).*$' '$1' })
    {module: $stem, commands: $commands}
})

for entry in $declared {
    if not ($entry.commands | is-empty) {
        assert-true ($aggregator | str contains $"export use ($entry.module).nu") $"($entry.module).nu is registered in utilities/mod.nu"

        let test_stem = ($entry.module | str replace --all '-' '_')
        let test_file = ($here | path join $"($test_stem)_test.nu")
        assert-true ($test_file | path exists) $"($test_file | path basename) exists for ($entry.module).nu"
    }
}

# 3. A non-`aux-` export would break the "glob import never shadows a builtin"
# rule, which is why internal.nu is not registered.
let bad_prefix = ($declared | get commands | flatten
    | where { |command| not ($command | str starts-with 'aux-') })
assert-equal $bad_prefix [] "every export is aux- prefixed"

# 4. INDEX <-> live commands: bijection, complete rows, duplicate exports and
# full signature (kind/type/optionality/default). This used to be hand-rolled
# here; it now lives in utilities/catalog-check.nu so the same check is
# available outside the suite.
let findings = (aux-catalog-check --no-fail)
assert-equal $findings [] "INDEX and the loaded commands are consistent"

# 5. Every command is named by a test. Comment lines are stripped and the text
# is tokenised on non-command characters, so `aux-grep` is not satisfied by
# `aux-grep-count`, and a mention in a comment does not count.
let sources = (glob ($here | path join '*.nu' | str replace --all '\' '/')
    | where { |p| ($p | path parse).stem not-in ['invariants_test' '_assert'] })
let test_text = ($sources
    | each { |p|
        open --raw $p
        | lines
        | where { |line| not ($line | str trim | str starts-with '#') }
        | str join "\n"
      }
    | str join "\n")
let tokens = ($test_text | str replace --regex --all '[^a-z0-9-]+' ' ' | split row ' ' | uniq)

let catalog = (aux-catalog)
let unreferenced = ($catalog | get command | where { |command| $command not-in $tokens })
assert-equal $unreferenced [] "every command is referenced by a test"

# 6. `exit` must never appear as the head of a subexpression. `exit` does not
# return, and inside an interpolated string a parenthesised group is a
# subexpression — so a message that interpolates it runs the `exit` builtin and
# kills the calling nu process with that status instead of raising. It shipped
# in two error messages and was silently untestable, because the failure is
# "nothing happened". `exit` as a plain statement (`if bad { exit 1 }`) is fine
# and is not matched: only a parenthesised one is.
let exit_needle = ('(' + 'exit')
let bad_exit = (glob ($repo | path join '**/*.nu' | str replace --all '\' '/')
    | each { |p|
        open --raw $p
        | lines
        | enumerate
        | where { |r| ($r.item | str contains $exit_needle) }
        | each { |r| $"($p | path relative-to $repo):($r.index + 1)" }
      }
    | flatten)
assert-equal $bad_exit [] "exit is never a subexpression head — that terminates nu instead of raising"

print $"invariants ok: ($catalog | length) commands, ($declared | length) modules"
