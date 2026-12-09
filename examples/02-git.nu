#!/usr/bin/env nu

# Demonstrates git and project/tooling discovery: aux-git-root, aux-git-branch,
# aux-git-changed, aux-git-log, aux-project-root, aux-tool-check,
# aux-semver-compare, aux-deps-check and the dev-env PATH helpers.
# README: 02-git.nu — inspect a throwaway repo and probe the toolchain.
# Parse-time form of `$env.FILE_PWD`, so the example runs from any directory.
const here = (path self | path dirname)
const repo = ($here | path dirname)
use ($repo | path join 'mod.nu') *

let root = ($env.TEMP | path join $"aux-example-git-(random uuid)" | path expand)
let repo = ($root | path join 'repo')
mkdir $repo

"first\n" | save -f ($repo | path join 'a.txt')
git -C $repo init -q
git -C $repo config user.email 'example@example.invalid'
git -C $repo config user.name 'auxutilities example'
git -C $repo add a.txt
git -C $repo commit -q -m 'first commit'
mkdir ($repo | path join 'src')
"fn main { }\n" | save -f ($repo | path join 'src' 'main.nu')
git -C $repo add src/main.nu
git -C $repo commit -q -m 'add main.nu'
git -C $repo mv a.txt renamed.txt
"fn main { print 1 }\n" | save -f ($repo | path join 'src' 'main.nu')
'untracked\n' | save -f ($repo | path join 'b.txt')

print '== aux-git-root / aux-git-branch =='
print {root: (aux-git-root $repo), branch: (aux-git-branch $repo)}

print '== aux-git-changed: work tree (rename + modification + untracked) =='
aux-git-changed $repo | print

print '== aux-git-changed --staged: only the index =='
aux-git-changed $repo --staged | print

print '== aux-git-log --count 2 =='
aux-git-log $repo --count 2 | print

print '== aux-project-root: walk up to a marker =='
print {found: (aux-project-root '.git' $repo), absent: (aux-project-root 'no-such-marker' $repo)}

print '== aux-tool-check: a missing tool is a row, not an error =='
aux-tool-check --tools [nu git powershell definitely-not-installed] | print

print '== aux-semver-compare: numeric, not lexical =='
print {'0.99 vs 0.106': (aux-semver-compare '0.99' '0.106'), '1.0 vs 0.117': (aux-semver-compare '1.0' '0.117')}

print '== aux-deps-check --only [git port]: readiness for those capabilities =='
let deps = (aux-deps-check --only [git port])
print {ready: $deps.ready, missing: $deps.missing, nu: $deps.nushell.version, meets_min: $deps.nushell.meets_min}

print '== aux-with-path: a directory is prepended only inside the closure =='
print {first_in_closure: (aux-with-path $root { $env.PATH.0 }), outside: ($env.PATH.0 != $root)}

print '== aux-rust-path / aux-with-rust-env: guarded, because MSYS2 may be absent =='
try {
  let ucrt = (aux-rust-path)
  print {ucrt: $ucrt, first_in_closure: (aux-with-rust-env { $env.PATH.0 })}
} catch { |err| print $"skipped: ($err.msg)" }

rm -rf $root
