#!/usr/bin/env nu

use _assert.nu *
use ../utilities/dev-env.nu *

assert-equal (aux-rust-path) 'C:\msys64\ucrt64\bin' "rust path"
assert-equal (aux-with-rust-env { $env.PATH | first }) 'C:\msys64\ucrt64\bin' "prepended PATH"

# --- aux-with-path ---

assert-equal (aux-with-path 'C:\Windows\System32' { $env.PATH | first }) 'C:\Windows\System32' "single path prepended"
assert-equal (aux-with-path ['C:\Windows\System32' 'C:\Windows'] { $env.PATH | first 2 | to nuon }) '["C:\\Windows\\System32", "C:\\Windows"]' "list keeps its order"
assert-equal (aux-with-path 'C:\Windows\System32' { $env.PATH | last }) ($env.PATH | last) "the rest of PATH is preserved"

assert-equal (try { aux-with-path 'C:\nope\nope' { 1 }; 'no-error' } catch { 'raised' }) 'raised' "missing path raises"
assert-equal (try { aux-with-path 'C:\Windows\System32\cmd.exe' { 1 }; 'no-error' } catch { 'raised' }) 'raised' "a file is not a directory"
