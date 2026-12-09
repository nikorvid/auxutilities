param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('List')]
    [string]$Action
)

# PowerShell 5.1 emits stdout in the OEM code page, and Nushell decodes it with
# the ANSI code page, so any non-ASCII character arrives mangled. Emit JSON with
# every non-ASCII character escaped as \uXXXX instead: ASCII is identical in
# every code page.
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

function ConvertTo-AsciiJson([string]$json) {
    $sb = New-Object System.Text.StringBuilder
    for ($i = 0; $i -lt $json.Length; $i++) {
        $ch = $json[$i]
        if ([int]$ch -lt 128) { [void]$sb.Append($ch); continue }
        $next = [char]0
        if ($i + 1 -lt $json.Length) { $next = $json[$i + 1] }
        if ([char]::IsHighSurrogate($ch)) {
            if ([char]::IsLowSurrogate($next)) {
                [void]$sb.AppendFormat('\u{0:x4}', [int]$ch)
                [void]$sb.AppendFormat('\u{0:x4}', [int]$next)
                $i++
            }
            else { [void]$sb.Append('\ufffd') }
        }
        elseif ([char]::IsLowSurrogate($ch)) {
            [void]$sb.Append('\ufffd')
        }
        else { [void]$sb.AppendFormat('\u{0:x4}', [int]$ch) }
    }
    return $sb.ToString()
}

switch ($Action) {
    'List' {
        # Win32_Process is the only cheap source of CommandLine on Windows:
        # Get-Process exposes neither the command line nor the parent pid.
        $items = @(
            Get-CimInstance Win32_Process -Property ProcessId, ParentProcessId, Name, CommandLine, CreationDate |
                ForEach-Object {
                    $started = $null
                    if ($null -ne $_.CreationDate) { $started = $_.CreationDate.ToString('o') }
                    [pscustomobject]@{
                        pid     = [int]$_.ProcessId
                        ppid    = [int]$_.ParentProcessId
                        name    = $_.Name
                        cmdline = $_.CommandLine
                        started = $started
                    }
                }
        )
        if ($items.Count -eq 0) { Write-Output '[]' }
        else { Write-Output (ConvertTo-AsciiJson (ConvertTo-Json -InputObject $items -Compress)) }
    }
}
