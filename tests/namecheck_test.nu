#!/usr/bin/env nu

use _assert.nu *
use ../utilities/namecheck.nu *

let fixture = ($env.TEMP | path join $"auxutilities-namecheck-($nu.pid)-(random int)")
mkdir $fixture

# A .nu file: real name, bogus name twice, and a comment that must be ignored.
let nu_file = ($fixture | path join 'sample.nu')
[
    '# aux-no-such-command in a comment is not a use'
    'aux-grep "x" .'
    'aux-no-such-command'
    'aux-no-such-command # repeated: the first line wins'
] | str join (char nl) | save -f $nu_file

# Comment-only files: a shebang, a comment, and an indented comment.
let comments_file = ($fixture | path join 'comments.nu')
[
    '#!/usr/bin/env nu'
    '# aux-no-such-command'
    '   # aux-another-bogus'
] | str join (char nl) | save -f $comments_file

# Markdown: only the ```nu fence is code. The prose, the sh fence and the
# heading all mention names that must not be reported.
let md_file = ($fixture | path join 'doc.md')
[
    '# aux-heading-bogus'
    'Prose mentioning aux-prose-bogus.'
    '```nu'
    'aux-grep "x" .'
    'aux-md-bogus'
    '```'
    '```sh'
    'aux-sh-bogus'
    '```'
    'After the fence, aux-after-bogus.'
] | str join (char nl) | save -f $md_file

let missing = ($fixture | path join 'does-not-exist.nu')

# Fence spelling must not change the scan: `nushell` and a `nu ...` info string
# are the same language as `nu`, in this tool and in aux-doc-samples.
let nushell_file = ($fixture | path join 'nushell.md')
[
    '```nushell'
    'aux-nushell-bogus'
    '```'
    '```nu title="demo"'
    'aux-info-bogus'
    '```'
] | str join (char nl) | save -f $nushell_file

let failure = (try {
        # --- exact value ---------------------------------------------------
        let result = (aux-name-check [$nu_file])
        assert-equal $result.files 1 "counts the input files"
        assert-equal $result.checked 2 "dedupes a name per file"
        assert-equal $result.unknown [{file: $nu_file, line: 3, name: 'aux-no-such-command'}] "reports the bogus name at its first line"

        # --- comments are not code -----------------------------------------
        let comments = (aux-name-check [$comments_file])
        assert-equal $comments.checked 0 "a comment-only file has no uses"
        assert-equal $comments.unknown [] "a name in a comment is not reported"

        # --- .md is scanned only inside a ```nu fence -----------------------
        let markdown = (aux-name-check [$md_file])
        assert-equal $markdown.checked 2 "scans the nu fence only"
        assert-equal $markdown.unknown [{file: $md_file, line: 5, name: 'aux-md-bogus'}] "only the fenced bogus name is reported"

        # --- nushell / nu-info fences are the same language ----------------
        let nushell = (aux-name-check [$nushell_file])
        assert-equal $nushell.checked 2 "nushell and nu-info fences are scanned"
        assert-equal ($nushell.unknown | get name) ['aux-nushell-bogus' 'aux-info-bogus'] "both spellings report their bogus name"
        assert-equal ($nushell.unknown | get line) [2 5] "each name keeps its line"

        # --- raises, with a reason ------------------------------------------
        assert-raises { aux-name-check [$nu_file] --fail } --match 'unknown names' "--fail raises with a summary"
        assert-raises { aux-name-check [$missing] } --match 'does-not-exist' "a missing file is named in the error"

        # --- empty input ----------------------------------------------------
        assert-equal (aux-name-check []) {checked: 0, files: 0, unknown: []} "an empty list returns zero counts"

        null
    } catch { |err|
        ($err.msg? | default "assertion failed")
    })

rm -rf $fixture
assert-equal ($fixture | path exists) false "fixture is cleaned up"

if not ($failure | is-empty) {
    error make { msg: $failure }
}
