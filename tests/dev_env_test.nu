#!/usr/bin/env nu

use _assert.nu *
use ../utilities/dev-env.nu *

let msys = 'C:\msys64\ucrt64\bin'
let sys32 = 'C:\Windows\System32'
let windows = 'C:\Windows'

let has_msys = ($msys | path exists)
let has_sys32 = ($sys32 | path exists)

# The runner treats a first `SKIP` line as "this file is gated here" and does
# not count it as a pass or a failure. Print before any assertion runs.
if not $has_msys { print 'SKIP msys2 toolchain not present' }
if not $has_sys32 { print 'SKIP C:\Windows\System32 not present' }

# --- MSYS2 toolchain (only when installed) ---

if $has_msys {
    assert-equal (aux-rust-path) $msys "rust path"
    assert-equal (aux-with-rust-env { $env.PATH | first }) $msys "prepended PATH"
}

# --- aux-with-path (only when the directories exist) ---

if $has_sys32 {
    assert-equal (aux-with-path $sys32 { $env.PATH | first }) $sys32 "single path prepended"
    assert-equal (aux-with-path [$sys32 $windows] { $env.PATH | first 2 }) [$sys32 $windows] "list keeps its order"
    assert-equal (aux-with-path $sys32 { $env.PATH | last }) ($env.PATH | last) "the rest of PATH is preserved"
}

# --- errors (no host paths needed) ---

assert-raises { aux-with-path 'C:\nope\nope' { 1 } } --match 'not a path'

# A relative entry is expanded before it reaches PATH, so the closure can `cd`
# out of the directory the relative path was written against. The scratch
# directory sits beside the working tree rather than under TEMP: `path
# relative-to` cannot cross drive roots, and CI checks out to D: while TEMP is
# on C:.
let rel_dir = (($env.PWD | path dirname) | path join 'auxutilities-dev-env-rel')
if ($rel_dir | path exists) { rm -rf $rel_dir }
mkdir $rel_dir
let rel = ($rel_dir | path relative-to (pwd) --walk-up)
let first_after_cd = (aux-with-path $rel { cd C:\; $env.PATH | first })
assert-equal $first_after_cd ($rel_dir | path expand) "a relative path survives a cd inside the closure"
rm -rf $rel_dir

let not_a_dir = ($env.TEMP | path join 'auxutilities-dev-env-not-a-dir.txt')
if ($not_a_dir | path exists) { rm -f $not_a_dir }
'x' | save --raw --force $not_a_dir
let file_failure = (try {
    do { assert-raises { aux-with-path $not_a_dir { 1 } } --match 'not a directory' }
    null
} catch { |err| ($err.msg? | default 'assertion failed') })
rm -f $not_a_dir
if not ($file_failure | is-empty) { error make { msg: $file_failure } }
