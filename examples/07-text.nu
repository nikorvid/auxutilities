#!/usr/bin/env nu

# Demonstrates text and file transforms: aux-text-squeeze, aux-text-lines,
# aux-file-backup and aux-file-normalize, on files created in temp.
# README: 07-text.nu — squeeze, list, back up and normalise line endings safely.
# Parse-time form of `$env.FILE_PWD`, so the example runs from any directory.
const here = (path self | path dirname)
const repo = ($here | path dirname)
use ($repo | path join 'mod.nu') *

let root = ($env.TEMP | path join $"aux-example-text-(random uuid)" | path expand)
mkdir $root

let padded = "  alpha  \n\n\tbeta\t\n\n"
$padded | save -f ($root | path join 'lines.txt')
let crlf = ($root | path join 'crlf.txt')
"one\r\ntwo\r\nthree\r\n" | save -f $crlf

print '== aux-text-squeeze: collapse whitespace runs and trim =='
aux-text-squeeze "  alpha   beta \n gamma  " | to nuon | print

print '== aux-text-lines: trimmed, non-empty lines only =='
aux-text-lines ($root | path join 'lines.txt') | print

print '== aux-file-backup --dry-run: plan before writing anything =='
(aux-file-backup $crlf --dry-run) | to nuon | print

print '== aux-file-backup: copy to crlf.txt.bak and verify the byte count =='
(aux-file-backup $crlf) | to nuon | print

print '== aux-file-backup: a second run refuses to clobber without --force =='
try { aux-file-backup $crlf | print } catch { |err| print $err.msg }

print '== aux-file-backup --force: overwrite the existing backup =='
(aux-file-backup $crlf --force) | to nuon | print

print '== aux-file-normalize lf --dry-run: a CRLF file would change =='
(aux-file-normalize $crlf lf --dry-run) | to nuon | print

print '== aux-file-normalize lf: rewrite in place, then idempotent on a second run =='
(aux-file-normalize $crlf lf) | to nuon | print
(aux-file-normalize $crlf lf) | to nuon | print

print '== aux-file-normalize crlf: convert back, changed is true again =='
(aux-file-normalize $crlf crlf) | to nuon | print
print {bytes_now: ((ls $crlf | get 0.size) | into int)}

rm -rf $root
