param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('Screenshot', 'MenuClick', 'Dialogs', 'AcceptDialog', 'Windows', 'Focus', 'Post', 'MouseClick')]
    [string]$Action,

    [int64]$Hwnd = 0,
    [string]$Path = '',
    [string]$Item = '',
    [int]$ProcessId = 0,
    [int64]$Msg = 0,
    [int64]$W = 0,
    [int64]$L = 0,
    [int]$X = 0,
    [int]$Y = 0,
    [string]$Button = 'left',
    [switch]$All,
    # Resolve the target and return the plan without sending anything.
    [switch]$DryRun,
    # Consent to act on the real desktop for this one call.
    [switch]$Yes,
    # Allow a message outside the small default set.
    [switch]$AnyMsg,
    # Allow a message that can destroy window state.
    [switch]$Force,
    # Which visible dialog to accept; -1 means "the only one".
    [int]$Index = -1
)

# A non-terminating error (a failed Bitmap.Save, for instance) must become a
# non-zero exit, or the caller is told "OK" for a screenshot that never landed.
$ErrorActionPreference = 'Stop'

# PowerShell 5.1 writes stdout in the OEM code page (CP437 here), which turns
# any non-ASCII window title into bytes the caller cannot decode. Every JSON
# payload is escaped to pure ASCII, which survives any code page.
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
            # A lone surrogate is not valid JSON; nu's parser rejects it.
            [void]$sb.Append('\ufffd')
        }
        else { [void]$sb.AppendFormat('\u{0:x4}', [int]$ch) }
    }
    return $sb.ToString()
}

# A non-ASCII path or menu label does not survive the native command line, so
# the caller passes it through the environment instead. An explicitly passed
# -Path/-Item wins: there is no way to clear AUX_PATH/AUX_ITEM from the Nushell
# side, so a stale ambient variable must not silently redirect a screenshot or
# a menu click.
if (-not $Path -and $env:AUX_PATH) { $Path = $env:AUX_PATH }
if (-not $Item -and $env:AUX_ITEM) { $Item = $env:AUX_ITEM }

$source = @'
using System;
using System.Text;
using System.Runtime.InteropServices;
using System.Drawing;

public static class AuWin32
{
    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }

    [StructLayout(LayoutKind.Sequential)]
    public struct POINT { public int X; public int Y; }

    [DllImport("dwmapi.dll")]
    public static extern int DwmGetWindowAttribute(IntPtr hwnd, int attr, out RECT rect, int size);

    [DllImport("user32.dll")]
    public static extern IntPtr GetMenu(IntPtr h);

    [DllImport("user32.dll")]
    public static extern IntPtr GetSubMenu(IntPtr h, int pos);

    [DllImport("user32.dll")]
    public static extern int GetMenuItemCount(IntPtr h);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern int GetMenuString(IntPtr h, int pos, StringBuilder text, int max, uint flags);

    [DllImport("user32.dll")]
    public static extern uint GetMenuItemID(IntPtr h, int pos);

    [DllImport("user32.dll")]
    public static extern bool PostMessage(IntPtr h, uint msg, IntPtr wParam, IntPtr lParam);

    public delegate bool EnumProc(IntPtr hwnd, IntPtr lParam);

    [DllImport("user32.dll")]
    public static extern bool EnumWindows(EnumProc proc, IntPtr lParam);

    [DllImport("user32.dll")]
    public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern int GetClassName(IntPtr h, StringBuilder cls, int max);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern int GetWindowText(IntPtr h, StringBuilder text, int max);

    [DllImport("user32.dll")]
    public static extern bool IsWindow(IntPtr h);

    [DllImport("user32.dll")]
    public static extern bool IsWindowVisible(IntPtr h);

    [DllImport("user32.dll")]
    public static extern bool IsIconic(IntPtr h);

    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr h, int cmd);

    [DllImport("user32.dll")]
    public static extern IntPtr GetForegroundWindow();

    [DllImport("user32.dll")]
    public static extern bool SetForegroundWindow(IntPtr h);

    [DllImport("user32.dll")]
    public static extern bool SetWindowPos(IntPtr h, IntPtr insertAfter, int x, int y, int cx, int cy, uint flags);

    [DllImport("user32.dll")]
    public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);

    [DllImport("user32.dll")]
    public static extern bool SetCursorPos(int x, int y);

    [DllImport("user32.dll")]
    public static extern IntPtr WindowFromPoint(POINT point);

    [DllImport("user32.dll")]
    public static extern IntPtr GetAncestor(IntPtr h, uint flags);

    [DllImport("user32.dll")]
    public static extern IntPtr GetDesktopWindow();

    [DllImport("user32.dll")]
    public static extern bool EnumChildWindows(IntPtr parent, EnumProc proc, IntPtr lParam);

    [DllImport("user32.dll")]
    public static extern int GetDlgCtrlID(IntPtr h);

    [DllImport("user32.dll")]
    public static extern void mouse_event(uint flags, uint dx, uint dy, uint data, UIntPtr extra);
}
'@

Add-Type -AssemblyName System.Drawing
Add-Type -TypeDefinition $source -ReferencedAssemblies 'System.Drawing'

# Handles are pointer-sized. A [int] parameter would reject anything above
# 2^31 and sign-extend a handle whose low word is negative.
function As-Hwnd([int64]$value) {
    if ($value -le 0) { throw "invalid hwnd: $value" }
    [IntPtr]::new($value)
}

function Get-Windows([int]$ownerPid, [bool]$wantAll) {
    $results = New-Object System.Collections.ArrayList
    $callback = [AuWin32+EnumProc] {
        param($hwnd, $lparam)
        if (-not $wantAll -and -not [AuWin32]::IsWindowVisible($hwnd)) { return $true }
        [uint32]$owner = 0
        [void][AuWin32]::GetWindowThreadProcessId($hwnd, [ref]$owner)
        if ($ownerPid -ne 0 -and $owner -ne $ownerPid) { return $true }
        $cls = New-Object System.Text.StringBuilder 256
        [void][AuWin32]::GetClassName($hwnd, $cls, $cls.Capacity)
        $title = New-Object System.Text.StringBuilder 512
        [void][AuWin32]::GetWindowText($hwnd, $title, $title.Capacity)
        [void]$results.Add([pscustomobject]@{
            hwnd    = [int64]$hwnd
            pid     = [int]$owner
            title   = $title.ToString()
            class   = $cls.ToString()
            visible = [bool][AuWin32]::IsWindowVisible($hwnd)
        })
        return $true
    }
    [void][AuWin32]::EnumWindows($callback, [IntPtr]::Zero)
    return $results
}

# Visible modal dialogs owned by a process. Invisible windows are skipped: the
# previous version returned every #32770, so dialogs[0] was arbitrary.
function Get-Dialogs([int]$ownerPid) {
    $results = New-Object System.Collections.ArrayList
    $callback = [AuWin32+EnumProc] {
        param($hwnd, $lparam)
        [uint32]$owner = 0
        [void][AuWin32]::GetWindowThreadProcessId($hwnd, [ref]$owner)
        if ($owner -eq $ownerPid) {
            $cls = New-Object System.Text.StringBuilder 64
            [void][AuWin32]::GetClassName($hwnd, $cls, $cls.Capacity)
            if ($cls.ToString() -eq '#32770' -and [AuWin32]::IsWindowVisible($hwnd)) {
                $title = New-Object System.Text.StringBuilder 256
                [void][AuWin32]::GetWindowText($hwnd, $title, $title.Capacity)
                [void]$results.Add([pscustomobject]@{
                    hwnd  = [int64]$hwnd
                    title = $title.ToString()
                })
            }
        }
        return $true
    }
    [void][AuWin32]::EnumWindows($callback, [IntPtr]::Zero)
    return $results
}

# Menu labels carry `&` mnemonics, an accelerator after a TAB ("&Open`tCtrl+O")
# and often a trailing ellipsis.
#
# MF_BYPOSITION (0x400) is required: flag 0 means MF_BYCOMMAND, so the position
# is looked up as a command id and GetMenuString returns nothing for every item
# whose id is not its index.
function Get-MenuText([IntPtr]$menu, [int]$pos) {
    $text = New-Object System.Text.StringBuilder 256
    [void][AuWin32]::GetMenuString($menu, $pos, $text, $text.Capacity, 0x400)
    return $text.ToString()
}

function Normalise-MenuText([string]$value) {
    $label = ($value -split "`t")[0]
    $label = $label -replace '&', ''
    $label = $label -replace '\.\.\.$', ''
    $label = $label -replace ([string][char]0x2026 + '$'), ''
    return $label.Trim()
}

function Find-MenuIndex([IntPtr]$menu, [string]$want) {
    $count = [AuWin32]::GetMenuItemCount($menu)
    $seen = New-Object System.Collections.ArrayList
    for ($i = 0; $i -lt $count; $i++) {
        $raw = Get-MenuText $menu $i
        if ($raw.Length -eq 0) { continue }
        # Show the label as Windows stores it, so the caller can copy it.
        [void]$seen.Add(($raw.Trim() -replace "`t", '  '))
        if ((Normalise-MenuText $raw) -eq $want) { return $i }
    }
    throw "menu item '$want' not found (available: $($seen -join ', '))"
}

# The window fields every plan record carries.
function Get-WindowInfo([IntPtr]$h) {
    [uint32]$owner = 0
    [void][AuWin32]::GetWindowThreadProcessId($h, [ref]$owner)
    $title = New-Object System.Text.StringBuilder 512
    [void][AuWin32]::GetWindowText($h, $title, $title.Capacity)
    $cls = New-Object System.Text.StringBuilder 256
    [void][AuWin32]::GetClassName($h, $cls, $cls.Capacity)
    [ordered]@{
        hwnd  = [int64]$h
        pid   = [int]$owner
        title = $title.ToString()
        class = $cls.ToString()
    }
}

# The window under a screen point, or the desktop when the point is on bare
# wallpaper. GA_ROOT (2) lifts a child control to its top-level window.
function Get-PointWindow([int]$x, [int]$y) {
    $point = New-Object AuWin32+POINT
    $point.X = $x
    $point.Y = $y
    $under = [AuWin32]::WindowFromPoint($point)
    if ($under -eq [IntPtr]::Zero) { $under = [AuWin32]::GetDesktopWindow() }
    $root = [AuWin32]::GetAncestor($under, 2)
    if ($root -ne [IntPtr]::Zero) { $under = $root }
    $under
}

# One record shape for every desktop-driving action:
# {action, target, planned, sent} — `sent: false` means nothing was delivered.
function Write-Plan([string]$action, $target, $planned, [bool]$sent) {
    $record = [ordered]@{
        action  = $action
        target  = $target
        planned = $planned
        sent    = $sent
    }
    Write-Output (ConvertTo-AsciiJson (ConvertTo-Json -InputObject $record -Compress -Depth 6))
}

# " 'Untitled - Notepad' (pid 4242)" — a title-less shell window falls back to
# its handle and class, so a refusal always names something the caller can find.
function Format-Target($target) {
    $label = $target.title
    if (-not $label) { $label = "#$($target.hwnd) $($target.class)" }
    else { $label = "'$label'" }
    "$label (pid $($target.pid))"
}

# The desktop gate. A real (non-dry) run needs --yes or
# AUX_ALLOW_DESKTOP_INPUT=1; the refusal carries the resolved target so an
# agent that only sees stderr can still tell what it almost did.
function Assert-DesktopAllowed([string]$action, [string]$phrase) {
    if ($Yes) { return }
    if ($env:AUX_ALLOW_DESKTOP_INPUT -eq '1') { return }
    Refuse "aux-$($action): refusing to $phrase; re-run with --yes, or --dry-run to inspect"
}

# Walk a menu path and return the item that would be clicked. Read-only, so a
# dry run can use it before the gate.
function Resolve-MenuItem([IntPtr]$menu, [string]$item) {
    $parts = $item -split '>'
    $current = $menu
    for ($i = 0; $i -lt $parts.Count - 1; $i++) {
        $index = Find-MenuIndex $current (Normalise-MenuText $parts[$i])
        $next = [AuWin32]::GetSubMenu($current, $index)
        if ($next -eq [IntPtr]::Zero) { throw "submenu not found: $($parts[$i])" }
        $current = $next
    }

    $leaf = Normalise-MenuText $parts[$parts.Count - 1]
    if ($leaf.Length -eq 0) { throw 'menu item path ends with an empty component' }
    $itemIndex = Find-MenuIndex $current $leaf
    $itemId = [AuWin32]::GetMenuItemID($current, $itemIndex)
    if ($itemId -eq -1 -or $itemId -eq 4294967295) {
        throw "menu item '$leaf' opens a submenu and cannot be clicked"
    }
    [ordered]@{ index = $itemIndex; item_id = [int64]$itemId; text = $leaf }
}

# Print one line to stderr and stop. A throw would be reformatted and wrapped,
# and the caller only reads the first stderr line.
function Refuse([string]$message) {
    [Console]::Error.WriteLine($message)
    exit 1
}

# The top-level failure path: reduce any terminating error to its first line,
# because the caller reads one stderr line and PowerShell's block buries it.
function Fail([string]$message) {
    $first = (($message -split "\r?\n")[0]).Trim()
    if (-not $first) { $first = 'unknown error' }
    [Console]::Error.WriteLine($first)
    exit 1
}

# The message policy for aux-window-post. Anything outside the default set needs
# --any-msg; anything that can destroy window state needs --any-msg and --force.
# Keys are [int64]: message ids are uint32, and a [int] key would neither hold
# 0x80000000..0xFFFFFFFF nor compare equal to a [int64] lookup for small ids.
$script:msg_names = @{
    [int64]0x0    = 'WM_NULL'
    [int64]0x10   = 'WM_CLOSE'
    [int64]0x11   = 'WM_QUERYENDSESSION'
    [int64]0x100  = 'WM_KEYDOWN'
    [int64]0x101  = 'WM_KEYUP'
    [int64]0x111  = 'WM_COMMAND'
    [int64]0x112  = 'WM_SYSCOMMAND'
    [int64]0xF060 = 'SC_CLOSE'
}
$script:msg_default = @(0x0, 0x111, 0x100, 0x101)
$script:msg_destructive = @(0x10, 0x11, 0x112, 0xF060)

function Get-MessagePolicy([int64]$id) {
    # Normalise as uint32 before lookup, so 0x80000000..0xFFFFFFFF are valid
    # ids rather than an [int] cast error.
    $key = [int64]($id -band [int64]0xFFFFFFFF)
    $name = if ($script:msg_names.ContainsKey($key)) { $script:msg_names[$key] } else { 'unknown' }
    [ordered]@{ id = $key; name = $name; hex = ('0x{0:X}' -f $key) }
}

# Buttons a dialog actually exposes, visible ones only, so a refusal can name
# them instead of claiming "no button" without evidence.
function Get-DialogButtons([IntPtr]$dialog) {
    $buttons = New-Object System.Collections.ArrayList
    $callback = [AuWin32+EnumProc] {
        param($h, $lparam)
        if (-not [AuWin32]::IsWindowVisible($h)) { return $true }
        $cls = New-Object System.Text.StringBuilder 64
        [void][AuWin32]::GetClassName($h, $cls, $cls.Capacity)
        if ($cls.ToString() -eq 'Button') {
            $text = New-Object System.Text.StringBuilder 256
            [void][AuWin32]::GetWindowText($h, $text, $text.Capacity)
            [void]$buttons.Add([ordered]@{
                    id   = [int64][AuWin32]::GetDlgCtrlID($h)
                    text = $text.ToString()
                })
        }
        return $true
    }
    [void][AuWin32]::EnumChildWindows($dialog, $callback, [IntPtr]::Zero)
    return $buttons
}

# "0: 'Save changes?', 1: 'Error'" — how a refusal lists candidate dialogs.
function Format-DialogList($dialogs) {
    (0..($dialogs.Count - 1) | ForEach-Object { "$($_): '$($dialogs[$_].title)'" }) -join ', '
}

try {
    switch ($Action) {
        'Screenshot' {
            $h = As-Hwnd $Hwnd
            if (-not $Path) { throw 'no output path' }
            if (Test-Path -LiteralPath $Path -PathType Container) { throw "output path is a directory: $Path" }
            if (-not [AuWin32]::IsWindow($h)) { throw "no such window: $Hwnd" }
            if ([AuWin32]::IsIconic($h)) { throw "window is minimised: $Hwnd" }

            $rect = New-Object AuWin32+RECT
            $size = [Runtime.InteropServices.Marshal]::SizeOf($rect)
            $hr = [AuWin32]::DwmGetWindowAttribute($h, 9, [ref]$rect, $size)
            if ($hr -ne 0) { throw "DwmGetWindowAttribute failed: $hr" }
            $width = $rect.Right - $rect.Left
            $height = $rect.Bottom - $rect.Top
            if ($width -le 0 -or $height -le 0) { throw 'invalid window bounds' }

            $bitmap = New-Object System.Drawing.Bitmap $width, $height
            $temp = "$Path.$PID.tmp"
            try {
                $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
                try {
                    $graphics.CopyFromScreen($rect.Left, $rect.Top, 0, 0, (New-Object System.Drawing.Size $width, $height))
                } finally { $graphics.Dispose() }
                # Save beside the target and rename, so an existing screenshot is
                # never truncated before the new one exists.
                $bitmap.Save($temp, [System.Drawing.Imaging.ImageFormat]::Png)
            } finally {
                $bitmap.Dispose()
            }

            if (-not (Test-Path -LiteralPath $temp)) { throw "screenshot was not written: $temp" }
            try {
                Move-Item -LiteralPath $temp -Destination $Path -Force
            } catch {
                # Never leave a multi-megabyte .tmp behind for the next lint run.
                Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue
                throw
            }
            if (-not (Test-Path -LiteralPath $Path)) { throw "screenshot was not written: $Path" }
            Write-Output 'OK'
        }
        'MenuClick' {
            $h = As-Hwnd $Hwnd
            if (-not [AuWin32]::IsWindow($h)) { throw "no such window: $Hwnd" }
            $target = Get-WindowInfo $h

            # The window is the target, so it is validated above; the gate sits
            # before any menu work so a refusal never depends on the item existing.
            if ($DryRun) {
                $menu = [AuWin32]::GetMenu($h)
                if ($menu -eq [IntPtr]::Zero) { throw 'window has no menu' }
                $item = (Resolve-MenuItem $menu $Item)
                $planned = [ordered]@{ path = $Item; item_id = $item.item_id; text = $item.text }
                Write-Plan 'menu-click' $target $planned $false
                break
            }

            Assert-DesktopAllowed 'menu-click' "click menu item '$Item' on $(Format-Target $target)"

            $menu = [AuWin32]::GetMenu($h)
            if ($menu -eq [IntPtr]::Zero) { throw 'window has no menu' }
            $item = (Resolve-MenuItem $menu $Item)
            $planned = [ordered]@{ path = $Item; item_id = $item.item_id; text = $item.text }
            if (-not [AuWin32]::PostMessage($h, 0x111, [IntPtr]$item.item_id, [IntPtr]::Zero)) {
                throw "PostMessage rejected for '$($item.text)'"
            }
            Write-Plan 'menu-click' $target $planned $true
        }
        'Dialogs' {
            $dialogs = @(Get-Dialogs $ProcessId)
            if ($dialogs.Count -eq 0) { Write-Output '[]' }
            else { Write-Output (ConvertTo-AsciiJson (ConvertTo-Json -InputObject $dialogs -Compress)) }
        }
        'AcceptDialog' {
            $dialogs = @(Get-Dialogs $ProcessId)

            if ($Index -ge 0) {
                if ($Index -ge $dialogs.Count) {
                    Refuse "aux-dialog-accept: index $Index is out of range; $(@($dialogs).Count) visible dialogs$(if ($dialogs.Count -gt 0) { " ($(Format-DialogList $dialogs))" })"
                }
                $chosen = $Index
            }
            else {
                if ($dialogs.Count -eq 0) { throw 'no dialog found' }
                if ($dialogs.Count -gt 1) {
                    Refuse "aux-dialog-accept: refusing: $($dialogs.Count) visible dialogs for pid $($ProcessId); pass --index to choose ($(Format-DialogList $dialogs))"
                }
                $chosen = 0
            }

            $hwnd = [IntPtr][int64]$dialogs[$chosen].hwnd
            if (-not [AuWin32]::IsWindow($hwnd)) {
                throw 'dialog disappeared before it could be accepted'
            }
            $target = [ordered]@{ pid = $ProcessId; hwnd = [int64]$hwnd; title = $dialogs[$chosen].title }

            # WM_COMMAND id 1 only means "accept" when the dialog actually has it.
            $buttons = @(Get-DialogButtons $hwnd)
            if (-not ($buttons | Where-Object { $_.id -eq 1 })) {
                $found = if ($buttons.Count -eq 0) { 'none' } else { ($buttons | ForEach-Object { "$($_.id): '$($_.text)'" }) -join ', ' }
                Refuse "aux-dialog-accept: dialog '$($dialogs[$chosen].title)' has no button id 1 (buttons: $found)"
            }

            $planned = [ordered]@{ index = $chosen; button_id = 1; buttons = $buttons }
            if ($DryRun) { Write-Plan 'dialog-accept' $target $planned $false; break }
            Assert-DesktopAllowed 'dialog-accept' "accept dialog $(Format-Target $target)"
            if (-not [AuWin32]::PostMessage($hwnd, 0x111, [IntPtr]1, [IntPtr]::Zero)) {
                throw 'PostMessage rejected for the dialog'
            }
            Write-Plan 'dialog-accept' $target $planned $true
        }
        'Windows' {
            $windows = @(Get-Windows -ownerPid $ProcessId -wantAll $All.IsPresent)
            if ($windows.Count -eq 0) { Write-Output '[]' }
            else { Write-Output (ConvertTo-AsciiJson (ConvertTo-Json -InputObject $windows -Compress)) }
        }
        'Focus' {
            $h = As-Hwnd $Hwnd
            if (-not [AuWin32]::IsWindow($h)) { throw "no such window: $Hwnd" }
            if ([AuWin32]::IsIconic($h)) { [void][AuWin32]::ShowWindow($h, 9) }

            $fg = [AuWin32]::SetForegroundWindow($h)
            if (-not $fg) {
                # Foreground lock: tap ALT first, the usual workaround.
                [AuWin32]::keybd_event(0x12, 0, 0, [UIntPtr]::Zero)
                [AuWin32]::keybd_event(0x12, 0, 2, [UIntPtr]::Zero)
                $fg = [AuWin32]::SetForegroundWindow($h)
            }

            $raised = $false
            if (-not $fg) {
                # Still refused: at least lift it to the top of the z-order.
                $raised = [AuWin32]::SetWindowPos($h, [IntPtr]::Zero, 0, 0, 0, 0, 0x0001 -bor 0x0002)
                $fg = [AuWin32]::GetForegroundWindow() -eq $h
            }

            if ($fg) { Write-Output 'OK' }
            elseif ($raised) { Write-Output 'RAISED' }
            else { throw "could not raise window $Hwnd" }
        }
        'Post' {
            $h = As-Hwnd $Hwnd
            if (-not [AuWin32]::IsWindow($h)) { throw "no such window: $Hwnd" }

            $target = Get-WindowInfo $h
            $info = Get-MessagePolicy ([int64]$Msg)
            $policy = 'default'
            if ($script:msg_destructive -contains $info.id) {
                if (-not ($AnyMsg -and $Force)) {
                    Refuse "aux-window-post: refusing $($info.hex) ($($info.name)) to $(Format-Target $target); it can destroy window state, so pass --any-msg --force, or --dry-run to inspect"
                }
                $policy = 'force'
            }
            elseif ($script:msg_default -notcontains $info.id) {
                if (-not $AnyMsg) {
                    Refuse "aux-window-post: refusing $($info.hex) ($($info.name)) to $(Format-Target $target); pass --any-msg to allow it, or --dry-run to inspect"
                }
                $policy = 'any-msg'
            }

            $planned = [ordered]@{
                msg    = $info.id
                name   = $info.name
                w      = [int64]$W
                l      = [int64]$L
                policy = $policy
            }
            if ($DryRun) { Write-Plan 'window-post' $target $planned $false; break }
            Assert-DesktopAllowed 'window-post' "post $($info.hex) to $(Format-Target $target)"
            if (-not [AuWin32]::PostMessage($h, [uint32]$Msg, [IntPtr]$W, [IntPtr]$L)) {
                throw "PostMessage failed for msg $Msg"
            }
            Write-Plan 'window-post' $target $planned $true
        }
        'MouseClick' {
            $down = 0; $up = 0
            switch ($Button.ToLower()) {
                'left' { $down = 0x0002; $up = 0x0004 }
                'right' { $down = 0x0008; $up = 0x0010 }
                'middle' { $down = 0x0020; $up = 0x0040 }
                default { throw "unknown button: $Button (use left, right or middle)" }
            }

            $target = Get-WindowInfo (Get-PointWindow $X $Y)
            $planned = [ordered]@{ x = $X; y = $Y; button = $Button.ToLower() }
            if ($DryRun) { Write-Plan 'mouse-click' $target $planned $false; break }
            Assert-DesktopAllowed 'mouse-click' "click ($X,$Y) $($Button.ToLower()) on $(Format-Target $target)"

            # Negative coordinates are valid: a monitor can sit left of or above
            # the primary one.
            if (-not [AuWin32]::SetCursorPos($X, $Y)) { throw "SetCursorPos failed: $X,$Y" }
            [AuWin32]::mouse_event($down, 0, 0, 0, [UIntPtr]::Zero)
            [AuWin32]::mouse_event($up, 0, 0, 0, [UIntPtr]::Zero)
            Write-Plan 'mouse-click' $target $planned $true
        }
    }

}
catch {
    Fail "$($_.Exception.Message)"
}
