#!/usr/bin/env nu

# Demonstrates window inspection on a self-closing fixture form: aux-window-list,
# aux-window-screenshot, aux-window-focus, aux-window-post (dry run),
# aux-menu-click (dry run), aux-mouse-click (dry run), aux-dialog-list and
# aux-dialog-accept (dry run, against a fixture message box).
# No clicks or messages are sent: message and click commands run with --dry-run,
# aux-window-focus only raises this script's own fixture, and the dialog is
# dismissed by stopping its fixture process.
# README: 05-windows.nu — list, capture, focus and plan input for fixture windows.
# Parse-time form of `$env.FILE_PWD`, so the example runs from any directory.
const here = (path self | path dirname)
const repo = ($here | path dirname)
use ($repo | path join 'mod.nu') *

let root = ($env.TEMP | path join $"aux-example-window-(random uuid)" | path expand)
mkdir $root
let stop_file = ($root | path join 'stop.txt')
let shot = ($root | path join 'window.png')
let script = ($root | path join 'window.ps1')

# A WinForms form that closes itself when the stop file appears (with a time
# limit, so a crash cannot leave it on screen forever).
let ps = (r#'Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$form = New-Object System.Windows.Forms.Form
$form.Text = 'auxutilities example window'
$form.Width = 360
$form.Height = 220
$form.StartPosition = 'CenterScreen'
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 100
$ticks = 0
$timer.Add_Tick({
  $script:ticks = $script:ticks + 1
  if ((Test-Path '__STOP__') -or ($script:ticks -gt 300)) { $form.Close() }
})
$timer.Start()
[System.Windows.Forms.Application]::Run($form)
'# | str replace '__STOP__' $stop_file)
$ps | save -f $script

job spawn { ^powershell -NoProfile -ExecutionPolicy Bypass -File $script } | ignore

# Wait for the fixture process, then for its top-level window, to appear.
mut fixture_pid = 0
for _ in 0..<50 {
  let hits = (aux-process-find 'powershell' --cmdline 'window.ps1')
  if not ($hits | is-empty) { $fixture_pid = ($hits | get 0.pid); break }
  sleep 100ms
}
if $fixture_pid == 0 { error make { msg: 'fixture window process did not start' } }

mut hwnd = 0
for _ in 0..<50 {
  let wins = (aux-window-list $fixture_pid | where title == 'auxutilities example window')
  if not ($wins | is-empty) { $hwnd = ($wins | get 0.hwnd); break }
  sleep 100ms
}
if $hwnd == 0 { error make { msg: 'fixture window did not appear' } }

print '== aux-window-list: visible top-level windows of the fixture process =='
aux-window-list $fixture_pid | print

print '== aux-window-list --all: every window, including hidden helper windows =='
aux-window-list $fixture_pid --all | select hwnd title class visible | print

print '== aux-window-screenshot: capture by DWM bounds into a temp PNG =='
aux-window-screenshot $hwnd $shot | print
ls $shot | select name size | print

print '== aux-window-focus: raise the fixture and try to foreground it =='
aux-window-focus $hwnd | print

print '== aux-mouse-click --dry-run: resolve the window under a point, click nothing =='
(aux-mouse-click 0 0 left --dry-run) | to nuon | print

print '== aux-window-post --dry-run: resolve the target, send nothing =='
(aux-window-post $hwnd 0 --dry-run) | to nuon | print

print '== aux-window-post --dry-run: a WM_CLOSE plan is validated, still unsent =='
(aux-window-post $hwnd 0x10 --any-msg --force --dry-run) | to nuon | print

print '== aux-menu-click --dry-run: expected refusal, the form has no menu =='
try { aux-menu-click $hwnd 'File>Exit' --dry-run | print } catch { |err| print $err.msg }

print '== aux-dialog-list: no modal dialogs belong to the window fixture =='
aux-dialog-list $fixture_pid | print

# A modal fixture with an OK/Cancel pair, so aux-dialog-accept has a button
# with id 1 to resolve. It is dismissed by stopping this job, never by posting.
let dialog_script = ($root | path join 'dialog.ps1')
r#'Add-Type -AssemblyName System.Windows.Forms
[void][System.Windows.Forms.MessageBox]::Show('fixture dialog', 'auxutilities example dialog', 'OKCancel', 'Information')
'# | save -f $dialog_script
let dialog_job = (job spawn { ^powershell -NoProfile -ExecutionPolicy Bypass -File $dialog_script })

mut dialog_pid = 0
for _ in 0..<80 {
  let hits = (aux-process-find 'powershell' --cmdline 'dialog.ps1')
  if not ($hits | is-empty) {
    let candidate = ($hits | get 0.pid)
    if not ((aux-dialog-list $candidate) | is-empty) { $dialog_pid = $candidate; break }
  }
  sleep 100ms
}
if $dialog_pid == 0 {
  job kill $dialog_job
  error make { msg: 'fixture dialog did not appear' }
}

print '== aux-dialog-list: the fixture message box (class #32770) =='
aux-dialog-list $dialog_pid | print

print '== aux-dialog-accept --dry-run: resolve button id 1, send nothing =='
(aux-dialog-accept $dialog_pid --dry-run) | to nuon | print

job kill $dialog_job
for _ in 0..<30 {
  if (aux-dialog-list $dialog_pid | is-empty) { break }
  sleep 100ms
}
print {dialogs_after_stop: (aux-dialog-list $dialog_pid | length)}

# Close the fixture through its stop file, then wait for the process to go.
'stop' | save -f $stop_file
for _ in 0..<50 {
  if (aux-process-find 'powershell' --cmdline 'window.ps1' | is-empty) { break }
  sleep 100ms
}
rm -rf $root
