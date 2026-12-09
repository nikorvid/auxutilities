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

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\check.ps1

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\check.ps1 -SkipExamples -AllowDirty
#>
[CmdletBinding()]
param(
    [switch]$SkipExamples,
    [switch]$SkipChecks,
    [switch]$SkipFixtures,
    [switch]$AllowDirty
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

$repoRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$nu = Get-Command nu -ErrorAction SilentlyContinue
if (-not $nu) { throw 'nu is not on PATH; install Nushell first' }
$catalogScript = "use '$repoRoot\mod.nu' *; (aux-catalog-check --no-fail) | to json --raw"
$syntaxScript = "use '$repoRoot\mod.nu' *; let f = ((glob utilities/*.nu) ++ (glob tests/*.nu)); {files: (`$f | length), diagnostics: (aux-nu-check `$f)} | to json --raw"
$namesScript = "use '$repoRoot\mod.nu' *; (aux-name-check ((glob snippets/*.nu) ++ (glob examples/*.nu) ++ (glob docs/*.md) ++ ['SKILL.md' 'AGENTS.md' 'README.md'])) | to json --raw"
$samplesScript = "use '$repoRoot\mod.nu' *; (aux-doc-samples ((glob docs/*.md) ++ ['SKILL.md' 'README.md' 'AGENTS.md'])) | to json --raw"
$samplesProbe = "use '$repoRoot\mod.nu' *; (scope commands | where name == 'aux-doc-samples' | length)"

function Show-Captured([string]$text) {
    # Keep a failing section readable: the tail is where the error usually is.
    $lines = @($text -split "`r?`n" | Where-Object { $_ -ne '' })
    $max = 60
    if ($lines.Count -le $max) {
        $lines | ForEach-Object { Write-Host "    $_" }
        return
    }
    $head = 10
    $tail = $max - $head
    $lines[0..($head - 1)] | ForEach-Object { Write-Host "    $_" }
    Write-Host "    ... $($lines.Count - $max) line(s) omitted ..."
    $lines[($lines.Count - $tail)..($lines.Count - 1)] | ForEach-Object { Write-Host "    $_" }
}

function Get-LastLine([string]$text) {
    $lines = @($text -split "`r?`n" | Where-Object { $_.Trim() -ne '' })
    if ($lines.Count -eq 0) { return '' }
    return $lines[$lines.Count - 1].Trim()
}

# Run a native command and capture stdout+stderr and its exit code. With
# $ErrorActionPreference = 'Stop', `2>&1` turns a native stderr line into a
# terminating NativeCommandError, so relax it for the duration of the call.
function Invoke-Native([string[]]$argv) {
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        if ($argv.Count -gt 1) {
            $text = & $argv[0] @($argv[1..($argv.Count - 1)]) 2>&1 | Out-String
        }
        else {
            $text = & $argv[0] 2>&1 | Out-String
        }
        $code = $LASTEXITCODE
    }
    finally { $ErrorActionPreference = $old }
    return [pscustomobject]@{ Code = $code; Text = $text }
}

# One row per section; Result is PASS, FAIL or SKIP.
$results = New-Object System.Collections.ArrayList

function Add-Result([string]$section, [string]$result, [string]$detail, [string]$time) {
    [void]$results.Add([pscustomobject]@{
            Section = $section
            Result  = $result
            Detail  = $detail
            Time    = $time
        })
}

function Start-Section([string]$label) {
    Write-Host "-> $label" -NoNewline
}

function Stop-Section([string]$result, [string]$time) {
    Write-Host "  $result  ($time)"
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
            Add-Result $section 'PASS' 'exit 0' $time
        }
        else {
            Stop-Section 'FAIL' $time
            Show-Captured $output
            Add-Result $section 'FAIL' "exit $code" $time
            $failed = $true
            $blocker = 'tests'
        }
    }

    # 2. examples -----------------------------------------------------------
    $section = 'examples'
    if ($SkipExamples) {
        Write-Host '-> examples     (skipped by -SkipExamples)'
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
            $detail = 'exit 0'
            if ($summary) { $detail = $summary }
            Add-Result $section 'PASS' $detail $time
        }
        else {
            Stop-Section 'FAIL' $time
            Show-Captured $output
            Add-Result $section 'FAIL' "exit $code" $time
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
            Add-Result $section 'PASS' '0 findings' $time
        }
        else {
            Stop-Section 'FAIL' $time
            if ($code -eq 0 -and -not $parseFailed) {
                $shown = @($findings | Select-Object -First 5 | ForEach-Object {
                        "$($_.check) $($_.command) $($_.detail)".Trim()
                    })
                $shown | ForEach-Object { Write-Host "    $_" }
                Add-Result $section 'FAIL' "$($findings.Count) finding(s)" $time
            }
            elseif ($parseFailed) {
                Show-Captured $output
                Add-Result $section 'FAIL' 'unparseable output' $time
            }
            else {
                Show-Captured $output
                Add-Result $section 'FAIL' "exit $code" $time
            }
            $failed = $true
            $blocker = 'catalogue'
        }
    }

    # 4. nushell syntax -----------------------------------------------------
    $section = 'syntax'
    if ($SkipChecks) {
        Write-Host '-> syntax       (skipped by -SkipChecks)'
        Add-Result $section 'SKIP' 'disabled by -SkipChecks' '-'
    }
    elseif ($blocker) {
        Add-Result $section 'SKIP' "blocked by $blocker" '-'
    }
    else {
        Start-Section 'syntax       (aux-nu-check utilities\*.nu tests\*.nu)'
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
                Add-Result $section 'PASS' "0 errors in $files file(s)" $time
            }
            else {
                Stop-Section 'FAIL' $time
                $errors | Select-Object -First 5 | ForEach-Object {
                    $msg = (($_.message -split "`r?`n")[0]).Trim()
                    Write-Host "    $($_.file): $msg"
                }
                Add-Result $section 'FAIL' "$($errors.Count) error(s) in $files file(s)" $time
                $failed = $true
                $blocker = 'syntax'
            }
        }
        else {
            Stop-Section 'FAIL' $time
            Show-Captured $output
            $detail = "exit $code"
            if ($parseFailed) { $detail = 'unparseable output' }
            Add-Result $section 'FAIL' $detail $time
            $failed = $true
            $blocker = 'syntax'
        }
    }

    # 5. aux- command names -------------------------------------------------
    $section = 'names'
    if ($SkipChecks) {
        Write-Host '-> names        (skipped by -SkipChecks)'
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
                Add-Result $section 'PASS' "checked $($report.checked), unknown 0" $time
            }
            else {
                Stop-Section 'FAIL' $time
                $unknown | Select-Object -First 10 | ForEach-Object {
                    Write-Host "    $($_.name) at $($_.file):$($_.line)"
                }
                if ($unknown.Count -gt 10) { Write-Host "    ... $($unknown.Count - 10) more ..." }
                Add-Result $section 'FAIL' "checked $($report.checked), unknown $($unknown.Count)" $time
                $failed = $true
                $blocker = 'names'
            }
        }
        else {
            Stop-Section 'FAIL' $time
            Show-Captured $output
            $detail = "exit $code"
            if ($parseFailed) { $detail = 'unparseable output' }
            Add-Result $section 'FAIL' $detail $time
            $failed = $true
            $blocker = 'names'
        }
    }

    # 6. documentation samples ---------------------------------------------
    $section = 'samples'
    if ($SkipChecks) {
        Write-Host '-> samples      (skipped by -SkipChecks)'
        Add-Result $section 'SKIP' 'disabled by -SkipChecks' '-'
    }
    elseif ($blocker) {
        Add-Result $section 'SKIP' "blocked by $blocker" '-'
    }
    else {
        $probe = Invoke-Native -argv @($nu.Source, '-c', $samplesProbe)
        $hasSamples = ($probe.Code -eq 0 -and $probe.Text.Trim() -eq '1')
        if (-not $hasSamples) {
            Write-Host '-> samples      SKIP (aux-doc-samples not yet built)'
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
                    Add-Result $section 'PASS' "$checked sample(s), 0 failed" $time
                }
                else {
                    Stop-Section 'FAIL' $time
                    $failures | Select-Object -First 5 | ForEach-Object {
                        Write-Host "    $(($_ | ConvertTo-Json -Compress -Depth 4))"
                    }
                    Add-Result $section 'FAIL' "$checked sample(s), $($failures.Count) failed" $time
                    $failed = $true
                    $blocker = 'samples'
                }
            }
            else {
                Stop-Section 'FAIL' $time
                Show-Captured $output
                $detail = "exit $code"
                if ($parseFailed) { $detail = 'unparseable output' }
                Add-Result $section 'FAIL' $detail $time
                $failed = $true
                $blocker = 'samples'
            }
        }
    }

    # 7. fixtures -----------------------------------------------------------
    $section = 'fixtures'
    if ($SkipFixtures) {
        Write-Host '-> fixtures     (skipped by -SkipFixtures)'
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
            Add-Result $section 'PASS' "$same/$total fixtures match" $time
        }
        else {
            Stop-Section 'FAIL' $time
            $bad = @($lines | Where-Object { $_ -match '^(DIFFERENT|missing)\s' })
            if ($bad.Count -gt 0) { $bad | ForEach-Object { Write-Host "    $_" } }
            else { Show-Captured $output }
            Add-Result $section 'FAIL' "$($bad.Count) fixture(s) differ" $time
            $failed = $true
            $blocker = 'fixtures'
        }
    }

    # 5. working tree -------------------------------------------------------
    $section = 'working tree'
    if ($blocker) {
        Add-Result $section 'SKIP' "blocked by $blocker" '-'
    }
    else {
        Start-Section 'working tree (git status --porcelain)'
        $gitPaths = @(& git status --porcelain)
        $code = $LASTEXITCODE
        if ($code -ne 0) {
            Stop-Section 'FAIL' '-'
            Add-Result $section 'FAIL' "git status exit $code" '-'
            $failed = $true
        }
        elseif ($gitPaths.Count -eq 0) {
            Stop-Section 'PASS' '-'
            Add-Result $section 'PASS' 'clean' '-'
        }
        else {
            $gitPaths | ForEach-Object { Write-Host "    $_" }
            if ($AllowDirty) {
                Stop-Section 'PASS' '-'
                Add-Result $section 'PASS' "$($gitPaths.Count) uncommitted path(s), allowed" '-'
            }
            else {
                Stop-Section 'FAIL' '-'
                Add-Result $section 'FAIL' "$($gitPaths.Count) uncommitted path(s)" '-'
                $failed = $true
            }
        }
    }
}
finally {
    Pop-Location
}

Write-Host ''
$results | Format-Table -AutoSize Section, Result, Detail, Time | Out-Host

if ($failed) {
    Write-Host 'pre-push check FAILED'
    exit 1
}
Write-Host 'pre-push check passed'
exit 0
