<#
.SYNOPSIS
    One-command pre-push gate: tests, examples, catalogue, syntax, names,
    samples, fixtures, clean tree.

.DESCRIPTION
    Runs these sections in order and stops at the first hard failure (sections
    after it are reported as SKIP, not executed):

        1. nu tests\run-tests.nu              (exit 0)
        2. nu examples\run-all.nu             (exit 0)
        3. aux-catalog-check                  (0 findings / no drift)
        4. aux-nu-check                       (no Error diagnostics)
        5. aux-name-check                     (no unknown aux- names)
        6. aux-doc-samples                    (no failing samples; SKIP if absent)
        7. make-fixtures.ps1 -Verify          (every fixture matches)
        8. git status --porcelain             (empty tree)

    Only the last non-empty lines of a section are printed while it runs; the
    full captured output of a failing section is shown before the summary.
    A compact `section | result | detail` table is printed at the end.

    With -Json nothing else is written to stdout: a single object is emitted,
    `{sections: [{name, result, detail, ms}], ok}`, for CI or an agent to read.

    Exit code is 0 only when every section passed; a section skipped by a
    switch does not count as a failure.

.PARAMETER SkipExamples
    Do not run examples\run-all.nu (saves about 30 seconds).

.PARAMETER SkipChecks
    Do not run the syntax, names, or samples sections.

.PARAMETER SkipFixtures
    Do not verify the binary fixtures in tests\fixtures.

.PARAMETER AllowDirty
    Report uncommitted paths but do not fail the working-tree section.

.PARAMETER Json
    Emit only the JSON summary on stdout; the human table and progress lines
    are suppressed. Exit codes are unchanged.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\check.ps1

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\check.ps1 -SkipExamples -AllowDirty

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\check.ps1 -Json | nu -c 'from json'
#>
[CmdletBinding()]
param(
    [switch]$SkipExamples,
    [switch]$SkipChecks,
    [switch]$SkipFixtures,
    [switch]$AllowDirty,
    [switch]$Json,

    # 'local' (default) is this machine, where a desktop session exists and the
    # opt-in UI tests may run. 'headless' is a CI runner: desktop input is forced
    # off, so the UI assertions skip instead of clicking something that is not
    # there.
    [ValidateSet('local', 'headless')]
    [string]$Tier = 'local'
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

# A leaked AUX_UI_TESTS in the environment would make the gate drive the real
# desktop on a runner. Clear it rather than trust the ambient value.
if ($Tier -eq 'headless') {
    Remove-Item Env:AUX_UI_TESTS -ErrorAction SilentlyContinue
}

$repoRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$nu = Get-Command nu -ErrorAction SilentlyContinue
if (-not $nu) { throw 'nu is not on PATH; install Nushell first' }
$catalogScript = "use '$repoRoot\mod.nu' *; (aux-catalog-check --no-fail) | to json --raw"
# syntax covers every .nu the repo ships. Templates carry a `.tmpl` suffix
# precisely so they are not live Nushell: a scaffold deliberately names a
# REPLACE_ME module, so it cannot pass a syntax check until copied.
$syntaxScript = "use '$repoRoot\mod.nu' *; let f = ((glob utilities/*.nu) ++ (glob tests/*.nu) ++ (glob examples/*.nu) ++ (glob snippets/*.nu) ++ (glob templates/*.nu) ++ ['mod.nu']); {files: (`$f | length), diagnostics: (aux-nu-check `$f)} | to json --raw"
$namesScript = "use '$repoRoot\mod.nu' *; (aux-name-check ((glob snippets/*.nu) ++ (glob examples/*.nu) ++ (glob docs/*.md) ++ ['SKILL.md' 'AGENTS.md' 'README.md'])) | to json --raw"
$samplesScript = "use '$repoRoot\mod.nu' *; (aux-doc-samples ((glob docs/*.md) ++ (glob snippets/*.md) ++ (glob templates/*.md) ++ ['SKILL.md' 'README.md' 'AGENTS.md'])) | to json --raw"
$samplesProbe = "use '$repoRoot\mod.nu' *; (scope commands | where name == 'aux-doc-samples' | length)"

# Human output is suppressed under -Json so stdout carries only the JSON object.
$script:quiet = [bool]$Json

function Say([string]$text) {
    if (-not $script:quiet) { $host.UI.WriteLine($text) }
}

function SayNoNewline([string]$text) {
    if (-not $script:quiet) { $host.UI.Write($text) }
}

function Show-Captured([string]$text) {
    # Keep a failing section readable: the tail is where the error usually is.
    $lines = @($text -split "`r?`n" | Where-Object { $_ -ne '' })
    $max = 60
    if ($lines.Count -le $max) {
        $lines | ForEach-Object { Say "    $_" }
        return
    }
    $head = 10
    $tail = $max - $head
    $lines[0..($head - 1)] | ForEach-Object { Say "    $_" }
    Say "    ... $($lines.Count - $max) line(s) omitted ..."
    $lines[($lines.Count - $tail)..($lines.Count - 1)] | ForEach-Object { Say "    $_" }
}

# The first line worth showing when a tool ran and failed: a FAIL verdict if
# the tool prints one, otherwise its first non-empty line.
function Get-FirstFailure([string]$text) {
    $lines = @($text -split "`r?`n" | Where-Object { $_.Trim() -ne '' })
    $hit = @($lines | Where-Object { $_ -match 'FAIL' } | Select-Object -First 1)
    if ($hit.Count -gt 0) { return $hit[0].Trim() }
    if ($lines.Count -gt 0) { return $lines[0].Trim() }
    return ''
}

function Get-LastLine([string]$text) {
    $lines = @($text -split "`r?`n" | Where-Object { $_.Trim() -ne '' })
    if ($lines.Count -eq 0) { return '' }
    return $lines[$lines.Count - 1].Trim()
}

# Run a native command and capture stdout+stderr and its exit code. With
# $ErrorActionPreference = 'Stop', `2>&1` turns a native stderr line into a
# terminating NativeCommandError, so relax it for the duration of the call.
#
# -DiscardStderr is for commands that write structured data to stdout only
# (`git status --porcelain`): a warning on stderr must not crash the run or be
# parsed as a path, so stderr is dropped and the exit code still decides.
function Invoke-Native([string[]]$argv, [switch]$DiscardStderr) {
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        if ($argv.Count -gt 1) {
            $arguments = @($argv[1..($argv.Count - 1)])
            if ($DiscardStderr) { $text = & $argv[0] @arguments 2>$null | Out-String }
            else { $text = & $argv[0] @arguments 2>&1 | Out-String }
        }
        else {
            if ($DiscardStderr) { $text = & $argv[0] 2>$null | Out-String }
            else { $text = & $argv[0] 2>&1 | Out-String }
        }
        $code = $LASTEXITCODE
    }
    finally { $ErrorActionPreference = $old }
    return [pscustomobject]@{ Code = $code; Text = $text }
}

# One row per section; Result is PASS, FAIL or SKIP.
$results = New-Object System.Collections.ArrayList

function Add-Result([string]$section, [string]$result, [string]$detail, [string]$time) {
    $ms = -1
    if ($time -match '^([0-9.]+)s$') { $ms = [int]([double]$Matches[1] * 1000) }
    [void]$results.Add([pscustomobject]@{
            Section = $section
            Result  = $result
            Detail  = $detail
            Time    = $time
            Ms      = $ms
        })
}

function Start-Section([string]$label) {
    SayNoNewline "-> $label"
}

function Stop-Section([string]$result, [string]$time) {
    Say "  $result  ($time)"
}

$failed = $false
$blocker = $null
$gitPaths = @()

Push-Location $repoRoot
try {
    # 1. test suite ---------------------------------------------------------
    $section = 'tests'
    if ($blocker) {
        Add-Result $section 'SKIP' "blocked by $blocker" '-'
    }
    else {
        Start-Section 'tests        (nu tests\run-tests.nu)'
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $r = Invoke-Native -argv @($nu.Source, 'tests\run-tests.nu')
        $output = $r.Text
        $code = $r.Code
        $sw.Stop()
        $time = '{0:0.0}s' -f $sw.Elapsed.TotalSeconds
        if ($code -eq 0) {
            Stop-Section 'PASS' $time
            $summary = Get-LastLine $output
            $detail = 'run-tests.nu: exit 0'
            if ($summary) { $detail = "run-tests.nu: $summary" }
            Add-Result $section 'PASS' $detail $time
        }
        else {
            Stop-Section 'FAIL' $time
            $first = Get-FirstFailure $output
            if ($first) { Say "    first: $first" }
            Show-Captured $output
            Add-Result $section 'FAIL' "run-tests.nu: exit $code" $time
            $failed = $true
            $blocker = 'tests'
        }
    }

    # 2. examples -----------------------------------------------------------
    $section = 'examples'
    if ($SkipExamples) {
        Say '-> examples     (skipped by -SkipExamples)'
        Add-Result $section 'SKIP' 'disabled by -SkipExamples' '-'
    }
    elseif ($blocker) {
        Add-Result $section 'SKIP' "blocked by $blocker" '-'
    }
    else {
        Start-Section 'examples     (nu examples\run-all.nu)'
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $r = Invoke-Native -argv @($nu.Source, 'examples\run-all.nu')
        $output = $r.Text
        $code = $r.Code
        $sw.Stop()
        $time = '{0:0.0}s' -f $sw.Elapsed.TotalSeconds
        $summary = Get-LastLine $output
        if ($code -eq 0) {
            Stop-Section 'PASS' $time
            $detail = 'run-all.nu: exit 0'
            if ($summary) { $detail = "run-all.nu: $summary" }
            Add-Result $section 'PASS' $detail $time
        }
        else {
            Stop-Section 'FAIL' $time
            $first = Get-FirstFailure $output
            if ($first) { Say "    first: $first" }
            Show-Captured $output
            Add-Result $section 'FAIL' "run-all.nu: exit $code" $time
            $failed = $true
            $blocker = 'examples'
        }
    }

    # 3. catalogue drift ----------------------------------------------------
    $section = 'catalogue'
    if ($blocker) {
        Add-Result $section 'SKIP' "blocked by $blocker" '-'
    }
    else {
        Start-Section 'catalogue    (aux-catalog-check)'
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $r = Invoke-Native -argv @($nu.Source, '-c', $catalogScript)
        $output = $r.Text
        $code = $r.Code
        $sw.Stop()
        $time = '{0:0.0}s' -f $sw.Elapsed.TotalSeconds
        $findings = @()
        $parseFailed = $false
        if ($code -eq 0) {
            try {
                $parsed = $output | ConvertFrom-Json
                # PS 5.1 turns an empty JSON array into $null; keep it empty.
                if ($null -ne $parsed) { $findings = @($parsed) }
            }
            catch { $parseFailed = $true }
        }
        if ($code -eq 0 -and -not $parseFailed -and $findings.Count -eq 0) {
            Stop-Section 'PASS' $time
            Add-Result $section 'PASS' 'aux-catalog-check: 0 findings' $time
        }
        else {
            Stop-Section 'FAIL' $time
            if ($code -eq 0 -and -not $parseFailed) {
                $shown = @($findings | Select-Object -First 5 | ForEach-Object {
                        "$($_.check) $($_.command) $($_.detail)".Trim()
                    })
                if ($shown.Count -gt 0) { Say "    first: $($shown[0])" }
                $shown | ForEach-Object { Say "    $_" }
                Add-Result $section 'FAIL' "aux-catalog-check: $($findings.Count) finding(s)" $time
            }
            elseif ($parseFailed) {
                $first = Get-FirstFailure $output
                if ($first) { Say "    first: $first" }
                Show-Captured $output
                Add-Result $section 'FAIL' 'aux-catalog-check: unparseable output' $time
            }
            else {
                $first = Get-FirstFailure $output
                if ($first) { Say "    first: $first" }
                Show-Captured $output
                Add-Result $section 'FAIL' "aux-catalog-check: exit $code" $time
            }
            $failed = $true
            $blocker = 'catalogue'
        }
    }

    # 4. nushell syntax -----------------------------------------------------
    $section = 'syntax'
    if ($SkipChecks) {
        Say '-> syntax       (skipped by -SkipChecks)'
        Add-Result $section 'SKIP' 'disabled by -SkipChecks' '-'
    }
    elseif ($blocker) {
        Add-Result $section 'SKIP' "blocked by $blocker" '-'
    }
    else {
        Start-Section 'syntax       (aux-nu-check mod.nu + repo *.nu)'
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $r = Invoke-Native -argv @($nu.Source, '-c', $syntaxScript)
        $output = $r.Text
        $code = $r.Code
        $sw.Stop()
        $time = '{0:0.0}s' -f $sw.Elapsed.TotalSeconds
        $report = $null
        $parseFailed = $false
        if ($code -eq 0) {
            try { $report = $output | ConvertFrom-Json } catch { $parseFailed = $true }
            if ($null -eq $report) { $parseFailed = $true }
        }
        $diagnostics = @()
        if (-not $parseFailed -and $null -ne $report) {
            $diagnostics = @($report.diagnostics)
        }
        $errors = @($diagnostics | Where-Object { $_.severity -eq 'Error' })
        if ($code -eq 0 -and -not $parseFailed) {
            $files = $report.files
            if ($errors.Count -eq 0) {
                Stop-Section 'PASS' $time
                Add-Result $section 'PASS' "aux-nu-check mod.nu + utilities/tests/examples/snippets/templates *.nu: 0 errors in $files file(s)" $time
            }
            else {
                Stop-Section 'FAIL' $time
                $first = $errors[0]
                $firstMsg = (($first.message -split "`r?`n")[0]).Trim()
                Say "    first: $($first.file): $firstMsg"
                $errors | Select-Object -First 5 | ForEach-Object {
                    $msg = (($_.message -split "`r?`n")[0]).Trim()
                    Say "    $($_.file): $msg"
                }
                Add-Result $section 'FAIL' "aux-nu-check mod.nu + utilities/tests/examples/snippets/templates *.nu: $($errors.Count) error(s) in $files file(s)" $time
                $failed = $true
                $blocker = 'syntax'
            }
        }
        else {
            Stop-Section 'FAIL' $time
            $first = Get-FirstFailure $output
            if ($first) { Say "    first: $first" }
            Show-Captured $output
            $detail = "aux-nu-check: exit $code"
            if ($parseFailed) { $detail = 'aux-nu-check: unparseable output' }
            Add-Result $section 'FAIL' $detail $time
            $failed = $true
            $blocker = 'syntax'
        }
    }

    # 5. aux- command names -------------------------------------------------
    $section = 'names'
    if ($SkipChecks) {
        Say '-> names        (skipped by -SkipChecks)'
        Add-Result $section 'SKIP' 'disabled by -SkipChecks' '-'
    }
    elseif ($blocker) {
        Add-Result $section 'SKIP' "blocked by $blocker" '-'
    }
    else {
        Start-Section 'names        (aux-name-check docs/examples/snippets)'
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $r = Invoke-Native -argv @($nu.Source, '-c', $namesScript)
        $output = $r.Text
        $code = $r.Code
        $sw.Stop()
        $time = '{0:0.0}s' -f $sw.Elapsed.TotalSeconds
        $report = $null
        $parseFailed = $false
        if ($code -eq 0) {
            try { $report = $output | ConvertFrom-Json } catch { $parseFailed = $true }
            if ($null -eq $report) { $parseFailed = $true }
        }
        if ($code -eq 0 -and -not $parseFailed) {
            $unknown = @($report.unknown)
            if ($unknown.Count -eq 0) {
                Stop-Section 'PASS' $time
                Add-Result $section 'PASS' "aux-name-check snippets/*.nu examples/*.nu docs/*.md + SKILL/AGENTS/README: checked $($report.checked), unknown 0" $time
            }
            else {
                Stop-Section 'FAIL' $time
                $first = $unknown[0]
                Say "    first: $($first.name) at $($first.file):$($first.line)"
                $unknown | Select-Object -First 10 | ForEach-Object {
                    Say "    $($_.name) at $($_.file):$($_.line)"
                }
                if ($unknown.Count -gt 10) { Say "    ... $($unknown.Count - 10) more ..." }
                Add-Result $section 'FAIL' "aux-name-check: checked $($report.checked), unknown $($unknown.Count)" $time
                $failed = $true
                $blocker = 'names'
            }
        }
        else {
            Stop-Section 'FAIL' $time
            $first = Get-FirstFailure $output
            if ($first) { Say "    first: $first" }
            Show-Captured $output
            $detail = "aux-name-check: exit $code"
            if ($parseFailed) { $detail = 'aux-name-check: unparseable output' }
            Add-Result $section 'FAIL' $detail $time
            $failed = $true
            $blocker = 'names'
        }
    }

    # 6. documentation samples ---------------------------------------------
    $section = 'samples'
    if ($SkipChecks) {
        Say '-> samples      (skipped by -SkipChecks)'
        Add-Result $section 'SKIP' 'disabled by -SkipChecks' '-'
    }
    elseif ($blocker) {
        Add-Result $section 'SKIP' "blocked by $blocker" '-'
    }
    else {
        $probe = Invoke-Native -argv @($nu.Source, '-c', $samplesProbe)
        $hasSamples = ($probe.Code -eq 0 -and $probe.Text.Trim() -eq '1')
        if (-not $hasSamples) {
            Say '-> samples      SKIP (aux-doc-samples not yet built)'
            Add-Result $section 'SKIP' 'aux-doc-samples not yet built' '-'
        }
        else {
            Start-Section 'samples      (aux-doc-samples docs/README/SKILL/AGENTS)'
            $sw = [Diagnostics.Stopwatch]::StartNew()
            $r = Invoke-Native -argv @($nu.Source, '-c', $samplesScript)
            $output = $r.Text
            $code = $r.Code
            $sw.Stop()
            $time = '{0:0.0}s' -f $sw.Elapsed.TotalSeconds
            $report = $null
            $parseFailed = $false
            if ($code -eq 0) {
                try { $report = $output | ConvertFrom-Json } catch { $parseFailed = $true }
            }
            if ($code -eq 0 -and -not $parseFailed) {
                $samples = @()
                if ($null -ne $report) {
                    if ($null -ne $report.results) { $samples = @($report.results) }
                    elseif ($null -ne $report.status) { $samples = @($report) }
                    elseif ($report -is [System.Array]) { $samples = @($report) }
                }
                $failures = @($samples | Where-Object { $_.status -eq 'fail' })
                $checked = $samples.Count
                if ($null -ne $report -and $null -ne $report.checked) { $checked = $report.checked }
                if ($failures.Count -eq 0) {
                    Stop-Section 'PASS' $time
                    $skipped = 0
                    if ($null -ne $report -and $null -ne $report.skipped) { $skipped = $report.skipped }
                    Add-Result $section 'PASS' "aux-doc-samples docs+snippets+templates *.md + SKILL/README/AGENTS: $checked sample(s), 0 failed, $skipped skipped" $time
                }
                else {
                    Stop-Section 'FAIL' $time
                    $first = ($failures[0] | ConvertTo-Json -Compress -Depth 4)
                    Say "    first: $first"
                    $failures | Select-Object -First 5 | ForEach-Object {
                        Say "    $(($_ | ConvertTo-Json -Compress -Depth 4))"
                    }
                    Add-Result $section 'FAIL' "aux-doc-samples: $checked sample(s), $($failures.Count) failed" $time
                    $failed = $true
                    $blocker = 'samples'
                }
            }
            else {
                Stop-Section 'FAIL' $time
                $first = Get-FirstFailure $output
                if ($first) { Say "    first: $first" }
                Show-Captured $output
                $detail = "aux-doc-samples: exit $code"
                if ($parseFailed) { $detail = 'aux-doc-samples: unparseable output' }
                Add-Result $section 'FAIL' $detail $time
                $failed = $true
                $blocker = 'samples'
            }
        }
    }

    # 7. fixtures -----------------------------------------------------------
    $section = 'fixtures'
    if ($SkipFixtures) {
        Say '-> fixtures     (skipped by -SkipFixtures)'
        Add-Result $section 'SKIP' 'disabled by -SkipFixtures' '-'
    }
    elseif ($blocker) {
        Add-Result $section 'SKIP' "blocked by $blocker" '-'
    }
    else {
        Start-Section 'fixtures     (make-fixtures.ps1 -Verify)'
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $hostExe = (Get-Process -Id $PID).Path
        $fixturesPath = Join-Path $repoRoot 'scripts\make-fixtures.ps1'
        $r = Invoke-Native -argv @($hostExe, '-NoProfile', '-ExecutionPolicy', 'Bypass',
            '-File', $fixturesPath, '-Verify')
        $output = $r.Text
        $code = $r.Code
        $sw.Stop()
        $time = '{0:0.0}s' -f $sw.Elapsed.TotalSeconds
        $lines = @($output -split "`r?`n" | Where-Object { $_.Trim() -ne '' })
        $same = @($lines | Where-Object { $_ -match '^same\s' }).Count
        $total = @($lines | Where-Object { $_ -match '^(same|DIFFERENT|missing)\s' }).Count
        if ($code -eq 0) {
            Stop-Section 'PASS' $time
            Add-Result $section 'PASS' "make-fixtures.ps1 -Verify tests/fixtures: $same/$total fixtures match" $time
        }
        else {
            Stop-Section 'FAIL' $time
            $bad = @($lines | Where-Object { $_ -match '^(DIFFERENT|missing)\s' })
            if ($bad.Count -gt 0) {
                Say "    first: $($bad[0])"
                $bad | ForEach-Object { Say "    $_" }
            }
            else {
                $first = Get-FirstFailure $output
                if ($first) { Say "    first: $first" }
                Show-Captured $output
            }
            Add-Result $section 'FAIL' "make-fixtures.ps1 -Verify: $($bad.Count) fixture(s) differ" $time
            $failed = $true
            $blocker = 'fixtures'
        }
    }

    # 8. working tree -------------------------------------------------------
    $section = 'working tree'
    if ($blocker) {
        Add-Result $section 'SKIP' "blocked by $blocker" '-'
    }
    else {
        Start-Section 'working tree (git status --porcelain)'
        $r = Invoke-Native -argv @('git', 'status', '--porcelain') -DiscardStderr
        $code = $r.Code
        $gitPaths = @($r.Text -split "`r?`n" | Where-Object { $_.Trim() -ne '' })
        if ($code -ne 0) {
            Stop-Section 'FAIL' '-'
            Add-Result $section 'FAIL' "git status --porcelain: exit $code" '-'
            $failed = $true
        }
        elseif ($gitPaths.Count -eq 0) {
            Stop-Section 'PASS' '-'
            Add-Result $section 'PASS' 'git status --porcelain: clean' '-'
        }
        else {
            if ($AllowDirty) {
                $gitPaths | ForEach-Object { Say "    $_" }
                Stop-Section 'PASS' '-'
                Add-Result $section 'PASS' "git status --porcelain: $($gitPaths.Count) uncommitted path(s), allowed" '-'
            }
            else {
                Say "    first: $($gitPaths[0].Trim())"
                $gitPaths | ForEach-Object { Say "    $_" }
                Stop-Section 'FAIL' '-'
                Add-Result $section 'FAIL' "git status --porcelain: $($gitPaths.Count) uncommitted path(s)" '-'
                $failed = $true
            }
        }
    }
}
finally {
    Pop-Location
}

if ($Json) {
    $sections = @($results | ForEach-Object {
            [pscustomobject]@{
                name   = $_.Section
                result = $_.Result
                detail = $_.Detail
                ms     = $_.Ms
            }
        })
    Write-Output ([pscustomobject]@{ sections = $sections; ok = (-not $failed); tier = $Tier } | ConvertTo-Json -Depth 5)
}
else {
    Say ''
    $results | Select-Object `
        @{ n = 'Section'; e = { $_.Section } },
        @{ n = 'Result'; e = { $_.Result } },
        @{ n = 'Detail'; e = { $_.Detail } },
        @{ n = 'Time'; e = { if ($_.Ms -lt 0) { '-' } else { '{0:0.0}s' -f ($_.Ms / 1000) } } } |
        Format-Table -AutoSize | Out-Host

    if ($failed) { Say 'pre-push check FAILED' }
    else { Say 'pre-push check passed' }
}

if ($failed) { exit 1 }
exit 0
