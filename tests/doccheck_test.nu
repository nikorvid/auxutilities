#!/usr/bin/env nu

# aux-doc-samples: fenced `nu` extraction, the skip rules, --fail, and a real
# repository document.

use _assert.nu *
use ../utilities/doccheck.nu *

let dir = ($env.TEMP | path join $"auxutilities-doccheck-($nu.pid)-(random int)")
mkdir $dir

let sample = ($dir | path join 'sample.md')
let skips = ($dir | path join 'skips.md')
let plain = ($dir | path join 'plain.md')

r#'
# sample

One passing block, one failing block, one placeholder, one other language.

```nu
print "ok"
```

```nu
print "boom"; exit 3
```

```nu
aux-demo <path>
```

```sh
echo this is not nushell
```
'# | save --force $sample

r#'
# skip rules

```nu
# skip-check
print 1
```

```nu
...
```

```nu
print "truncated" …
```
'# | save --force $skips

r#'
# no samples

```js
console.log("not nushell")
```
'# | save --force $plain

let failure = (try {
        # --- one pass, one fail, one skip, non-nu fence untouched ----------

        let report = (aux-doc-samples [$sample])
        assert-equal $report.files 1 "files counts the input paths"
        assert-equal $report.checked 2 "checked counts only executed blocks"
        assert-equal $report.skipped 1 "skipped counts the placeholder block"
        assert-equal ($report.results | length) 3 "only nu fences become results"
        assert-equal ($report.results | get block) [1 2 3] "blocks are numbered in order"

        let passed = ($report.results | where status == 'pass' | first)
        assert-equal $passed.block 1 "first block passes"
        assert-equal $passed.exit 0 "a pass has exit 0"
        assert-equal $passed.detail '' "a pass has no detail"

        let failed = ($report.results | where status == 'fail' | first)
        assert-equal $failed.block 2 "second block fails"
        assert-equal $failed.exit 3 "a fail keeps the child's exit code"
        assert-true ($failed.detail =~ 'boom') "a fail keeps the last output lines"

        let skipped_block = ($report.results | where status == 'skip' | first)
        assert-equal $skipped_block.block 3 "placeholder block is skipped"
        assert-equal $skipped_block.exit null "a skip has no exit code"
        assert-true ($skipped_block.detail =~ 'placeholder') "a skip names its rule"

        # --- --fail raises, naming the first failing block -----------------

        assert-raises { aux-doc-samples [$sample] --fail } --match 'sample.md block 2' "--fail names the first failing block"

        # --- every skip rule is counted ------------------------------------

        let skip_report = (aux-doc-samples [$skips])
        assert-equal $skip_report.checked 0 "skip-rule file runs nothing"
        assert-equal $skip_report.skipped 3 "all three skip rules fire"
        let reasons = ($skip_report.results | get detail)
        assert-true ($reasons | any { |r| $r =~ 'skip-check' }) "# skip-check is named"
        assert-true ($reasons | any { |r| $r =~ 'bare \.\.\.' }) "bare ... is named"
        assert-true ($reasons | any { |r| $r =~ 'ends in' }) "trailing ellipsis is named"

        # --- a file with no nu blocks is a clean zero ----------------------

        let empty_report = (aux-doc-samples [$plain])
        assert-equal $empty_report.files 1 "no-fence file still counts as a file"
        assert-equal $empty_report.checked 0 "no-fence file checks nothing"
        assert-equal $empty_report.skipped 0 "no-fence file skips nothing"
        assert-equal $empty_report.results [] "no-fence file has no results"

        # --- errors --------------------------------------------------------

        assert-raises { aux-doc-samples [($dir | path join 'nope.md')] } --match 'no such file' "a missing file raises by name"
        assert-raises { aux-doc-samples [$dir] } --match 'not a file' "a directory raises rather than reading nothing"
        assert-raises { aux-doc-samples [] } --match 'must not be empty' "an empty file list raises"

        # --- the repository's own SKILL.md runs clean ----------------------

        let repo = ($env.FILE_PWD | path dirname)
        let skill = (aux-doc-samples [($repo | path join 'SKILL.md')] --fail)
        assert-true ($skill.checked >= 1) "SKILL.md has at least one executed block"
        assert-equal ($skill.results | where status == 'fail' | length) 0 "SKILL.md has no failing block"

        null
    } catch { |err|
        ($err.msg? | default "assertion failed")
    })

rm -rf $dir
assert-equal ($dir | path exists) false "fixture is cleaned up"

if not ($failure | is-empty) {
    error make { msg: $failure }
}

print 'doccheck tests: aux-doc-samples ok'
