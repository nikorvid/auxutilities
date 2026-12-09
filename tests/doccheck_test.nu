#!/usr/bin/env nu

# aux-doc-samples: fenced `nu` extraction, the skip rules, --fail, and a real
# repository document.

use _assert.nu *
use ../utilities/doccheck.nu *
use ../utilities/internal.nu [fence-language]

let dir = ($env.TEMP | path join $"auxutilities-doccheck-($nu.pid)-(random int)")
mkdir $dir

let sample = ($dir | path join 'sample.md')
let skips = ($dir | path join 'skips.md')
let plain = ($dir | path join 'plain.md')
let nushell = ($dir | path join 'nushell.md')
let bom = ($dir | path join 'bom.md')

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

```nu
Get-Process <PID>
```

```nu
cd <PATH>
```
'# | save --force $skips

r#'
# no samples

```js
console.log("not nushell")
```
'# | save --force $plain

r#'
# fence spelling

```nushell
print "nushell fence"
```

```nu title="demo"
print "nu info fence"
```

```nushell
aux-nushell-bogus
```
'# | save --force $nushell

# A UTF-8 BOM immediately before the opening fence: a raw `lines` reads the
# BOM as part of the fence and misses the block.
[
    ("\u{FEFF}" + '```nu')
    'print "bom ok"'
    '```'
] | str join (char nl) | save --raw --force $bom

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
        assert-equal $skip_report.skipped 5 "all five skip blocks are excluded"
        let reasons = ($skip_report.results | get detail)
        assert-true ($reasons | any { |r| $r =~ 'skip-check' }) "# skip-check is named"
        assert-true ($reasons | any { |r| $r =~ 'bare \.\.\.' }) "bare ... is named"
        assert-true ($reasons | any { |r| $r =~ 'ends in' }) "trailing ellipsis is named"
        assert-equal (($reasons | where { |r| $r =~ 'placeholder' }) | length) 2 "lowercase and uppercase placeholders both skip"

        # --- a file with no nu blocks is a clean zero ----------------------

        let empty_report = (aux-doc-samples [$plain])
        assert-equal $empty_report.files 1 "no-fence file still counts as a file"
        assert-equal $empty_report.checked 0 "no-fence file checks nothing"
        assert-equal $empty_report.skipped 0 "no-fence file skips nothing"
        assert-equal $empty_report.results [] "no-fence file has no results"

        # --- nushell and `nu ...` fences are executed like `nu` ------------
        let fence_report = (aux-doc-samples [$nushell])
        assert-equal $fence_report.checked 3 "nushell and nu-info fences are executed"
        assert-equal ($fence_report.results | get block) [1 2 3] "fence spellings keep block order"
        assert-equal ($fence_report.results | where status == 'pass' | length) 2 "valid nushell blocks pass"
        assert-equal ($fence_report.results | where status == 'fail' | length) 1 "the unknown aux name was actually run"

        # --- a BOM before the opening fence does not hide the block --------
        let bom_report = (aux-doc-samples [$bom])
        assert-equal $bom_report.checked 1 "a BOM document still parses"
        assert-equal ($bom_report.results | get status) ['pass'] "the BOM block runs"

        # --- errors --------------------------------------------------------

        assert-raises { aux-doc-samples [($dir | path join 'nope.md')] } --match 'no such file' "a missing file raises by name"
        assert-raises { aux-doc-samples [$dir] } --match 'not a file' "a directory raises rather than reading nothing"
        assert-raises { aux-doc-samples [] } --match 'must not be empty' "an empty file list raises"

        # --- a machine-absolute `use` in a doc is not portable -------------
        # `use` resolves at parse time, so a sample naming C:\workspace2\... can
        # only pass on the machine that has that directory. It passed locally
        # for months and failed on the first runner. `# skip-check` is the only
        # honest way to keep such a block.
        let repo = ($env.FILE_PWD | path dirname)
        let doc_files = (
            (glob ($repo | path join '*.md' | str replace --all '\' '/'))
            ++ (glob ($repo | path join 'docs/*.md' | str replace --all '\' '/'))
            ++ (glob ($repo | path join 'snippets/*.md' | str replace --all '\' '/'))
        )
        mut absolute_use = []
        for file in $doc_files {
            mut in_block = false
            mut block_no = 0
            mut block_lines = []
            for line in (open --raw $file | lines) {
                if (fence-language $line) != null {
                    $in_block = true
                    $block_no += 1
                    $block_lines = []
                    continue
                }
                if $in_block and (($line | str trim) | str starts-with '```') {
                    let has_absolute = ($block_lines | any { |l| $l =~ '^\s*use\s+.*[A-Za-z]:[\\/]' })
                    let gated = ($block_lines | any { |l| $l =~ '#\s*skip-check' })
                    if $has_absolute and not $gated {
                        $absolute_use = ($absolute_use ++ [$"($file | path relative-to $repo) block ($block_no)"])
                    }
                    $in_block = false
                    continue
                }
                if $in_block { $block_lines = ($block_lines ++ [$line]) }
            }
        }
        assert-equal $absolute_use [] "no doc sample loads a module by absolute path unless skip-checked"

        # --- the repository's own SKILL.md runs clean ----------------------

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
