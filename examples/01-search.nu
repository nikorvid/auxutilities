#!/usr/bin/env nu

# Demonstrates file search and command discovery: aux-grep, aux-grep-count,
# aux-file-excerpt, aux-catalog, aux-find-command, aux-catalog-check and
# aux-project-root.
# README: 01-search.nu — grep a fixture tree, pull edit anchors, and discover commands.
# Parse-time form of `$env.FILE_PWD`, so the example runs from any directory.
const here = (path self | path dirname)
const repo = ($here | path dirname)
use ($repo | path join 'mod.nu') *

let root = ($env.TEMP | path join $"demo-search-(random uuid)" | path expand)
mkdir ($root | path join 'src')
mkdir ($root | path join 'docs')

"TODO: fix the parser\nlet value = 1\n" | save -f ($root | path join 'docs' 'notes.md')
"fn main {\n    echo \"TODO: tidy this up\"\n}\n" | save -f ($root | path join 'src' 'main.nu')
"# plain file without a match\nlet x = 10\n" | save -f ($root | path join 'src' 'other.nu')

print '== aux-grep: TODO (case-insensitive) across the fixture tree =='
let hits = (aux-grep 'todo' $root --ignore-case)
$hits | print

print '== aux-grep-count: number of matching lines =='
aux-grep-count 'TODO' $root --ignore-case | print

print '== aux-grep: limit to .md files =='
aux-grep 'TODO' $root --ext [md] | print

print '== aux-file-excerpt: two lines of context around "let x" =='
aux-file-excerpt ($root | path join 'src' 'other.nu') --pattern 'let x' --context 1 | print

print '== aux-catalog: commands documented in INDEX.md =='
let catalog = (aux-catalog)
print {commands: ($catalog | length), modules: ($catalog.module | uniq | length)}

print '== aux-find-command: what handles "port"? =='
aux-find-command 'port' | select command module | print

print '== aux-catalog-check: INDEX.md and the loaded commands agree =='
let drift = (aux-catalog-check --no-fail)
print {problems: ($drift | length)}

print '== aux-project-root: find the repository from any directory =='
aux-project-root | path relative-to $repo | print

rm -rf $root
