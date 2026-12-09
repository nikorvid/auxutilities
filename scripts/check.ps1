<#
.SYNOPSIS
    One-command pre-push check: test suite plus a clean working tree.

.DESCRIPTION
    Runs the Nushell test suite from the repository root, then lists every
    uncommitted path from `git status --porcelain`. Exits 1 if the suite fails
    or the tree is dirty (including untracked files), 0 only when both pass.

    This is deliberately strict: it is meant to run immediately before a push,
    when the only acceptable tree is the one being pushed.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\check.ps1
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

$repoRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$nu = Get-Command nu -ErrorAction SilentlyContinue
if (-not $nu) { throw 'nu is not on PATH; install Nushell first' }

Push-Location $repoRoot
try {
    $failed = $false

    Write-Host '== tests =='
    & $nu.Source 'tests\run-tests.nu'
    if ($LASTEXITCODE -ne 0) {
        Write-Host "tests failed (exit $LASTEXITCODE)"
        $failed = $true
    }

    Write-Host ''
    Write-Host '== working tree =='
    $dirty = @(& git status --porcelain)
    if ($dirty.Count -gt 0) {
        $dirty | ForEach-Object { Write-Host "  $_" }
        Write-Host "$($dirty.Count) uncommitted path(s)"
        $failed = $true
    }
    else {
        Write-Host 'clean'
    }

    Write-Host ''
    if ($failed) { exit 1 }
    Write-Host 'pre-push check passed'
}
finally { Pop-Location }
