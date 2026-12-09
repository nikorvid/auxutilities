#!/usr/bin/env nu

use _assert.nu *
use ../mod.nu *

# Check that a `# Example` block runs for every command that has one.
let index = ($env.FILE_PWD | path dirname | path join 'INDEX.md')

# The table itself: every documented command must exist, and vice versa.
let catalog = (aux-catalog)
let documented = ($catalog | get command | sort)
let live = (scope commands | where { |c| $c.name | str starts-with 'aux-' } | get name | sort)

assert-equal $documented $live "INDEX.md and the loaded commands agree"

let incomplete = ($catalog | where { |r|
    ($r.command | is-empty) or ($r.module | is-empty) or ($r.signature | is-empty) or ($r.description | is-empty)
})
assert-equal ($incomplete | length) 0 "every INDEX row is complete"

# Every command is named somewhere under tests/ (called, or explicitly gated).
# Exclude the invariant file itself and the assert helpers, or a name could
# satisfy the check merely by appearing in this list.
let tests_dir = ($env.FILE_PWD)
let sources = (glob ($tests_dir | path join '*.nu' | str replace --all '\' '/')
    | where { |p| ($p | path parse).stem not-in ['invariants_test' '_assert'] })
let test_text = ($sources | each { |p| open --raw $p } | str join "\n")
let unreferenced = ($catalog | get command | where { |c| not ($test_text | str contains $c) })
assert-equal $unreferenced [] "every command is referenced by a test"

# Modules: registered in the aggregator, and no duplicate export names.
let utils = ($tests_dir | path dirname | path join 'utilities')
let module_files = (glob ($utils | path join '*.nu' | str replace --all '\' '/') | where { |p|
    ($p | path parse).stem not-in ['mod' 'internal' '_template']
})

let aggregator = (open --raw ($utils | path join 'mod.nu'))
for file in $module_files {
    let stem = (($file | path parse).stem)
    assert-true ($aggregator | str contains $"export use ($stem).nu") $"($stem).nu is registered in utilities/mod.nu"
}

let declared = ($module_files | each { |file|
    let stem = (($file | path parse).stem)
    open --raw $file
    | lines
    | where { |line| $line | str starts-with 'export def ' }
    | each { |line|
        {command: ($line | str replace --regex '^export def ([^\s\[]+).*$' '$1'), module: $stem}
    }
} | flatten)

let duplicates = ($declared
    | group-by command
    | transpose name rows
    | where { |row| ($row.rows | length) > 1 }
    | get name)
assert-equal $duplicates [] "no command is exported by two modules"

# A non-`aux-` export would break the "glob import never shadows a builtin" rule.
let bad_prefix = ($declared | get command | where { |c| not ($c | str starts-with 'aux-') })
assert-equal $bad_prefix [] "every export is aux- prefixed"

# Signature drift: INDEX must agree with the real command signature.
# Compare only the parameter *names*, which catches a flag/positional flip or a
# missing parameter without re-implementing Nushell's type renderer.
def param_names [signature: string] {
    let inner = ($signature | str trim | str trim --left --char '[' | str trim --right --char ']')
    if ($inner | str trim | is-empty) { return [] }
    $inner
    | split row ','
    | each { |p| $p | str trim | split row ':' | get 0 | str trim | str replace --all '--' '' | str replace --all '?' '' | str replace --all '_' '-' }
}

let drifted = ($catalog | each { |row|
    let cmd = (scope commands | where name == $row.command)
    if ($cmd | is-empty) {
        {command: $row.command, issue: 'not loaded'}
    } else {
        let live_sig = ($cmd.0.signatures | columns | each { |k| $cmd.0.signatures | get $k } | flatten
            | where { |p| $p.parameter_type in ['positional' 'named' 'switch'] }
            | get parameter_name
            | each { |n| $n | str replace --all '_' '-' })
        let doc_sig = (param_names $row.signature)
        if ($live_sig | sort) != ($doc_sig | sort) {
            {command: $row.command, issue: 'signature', doc: $doc_sig, live: $live_sig}
        } else {
            null
        }
    }
} | where { |r| $r != null })

assert-equal $drifted [] "INDEX signatures match the commands"

print $"invariants ok: ($documented | length) commands, ($module_files | length) modules"
