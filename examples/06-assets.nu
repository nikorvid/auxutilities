#!/usr/bin/env nu

# Demonstrates asset linting and visual-baseline handling: aux-asset-lint,
# aux-shot-accept and aux-shot-diff, over PNG/text fixtures made in temp.
# README: 06-assets.nu — lint a fixture asset tree, then promote and diff a golden image.
# Parse-time form of `$env.FILE_PWD`, so the example runs from any directory.
const here = (path self | path dirname)
const repo = ($here | path dirname)
use ($repo | path join 'mod.nu') *

let root = ($env.TEMP | path join $"aux-example-assets-(random uuid)" | path expand)
let good = ($root | path join 'good')
let bad = ($root | path join 'bad')
let golden = ($root | path join 'baselines' 'golden.png')
mkdir $good
mkdir $bad

# Real PNGs: a 16x16 icon, a 10x10 non-power-of-two, and 256x256 noise that
# exceeds a 1 KB budget. Generated in-process so no image tool is required.
let maker = ($root | path join 'make-png.ps1')
let ps = (r#'Add-Type -AssemblyName System.Drawing
function Save-Png($path, $w, $h, $noise) {
  $bmp = New-Object System.Drawing.Bitmap $w, $h
  if ($noise) {
    for ($x = 0; $x -lt $w; $x++) {
      for ($y = 0; $y -lt $h; $y++) {
        $bmp.SetPixel($x, $y, [System.Drawing.Color]::FromArgb(255, (Get-Random 256), (Get-Random 256), (Get-Random 256)))
      }
    }
  } else {
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.Clear([System.Drawing.Color]::CornflowerBlue)
    $g.Dispose()
  }
  $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose()
}
Save-Png '__GOOD__\icon.png' 16 16 $false
Save-Png '__BAD__\wide.png' 10 10 $false
Save-Png '__BAD__\big.png' 256 256 $true
'# | str replace --all '__GOOD__' $good | str replace --all '__BAD__' $bad)
$ps | save -f $maker
^powershell -NoProfile -ExecutionPolicy Bypass -File $maker | ignore

# A disallowed extension and a badly named copy of the good icon.
'not an image\n' | save -f ($bad | path join 'logo.xyz')
cp ($good | path join 'icon.png') ($bad | path join 'Bad Name.PNG')

print '== aux-asset-lint: a clean directory returns an empty list =='
aux-asset-lint $good | print

print '== aux-asset-lint: naming, extension, size and power-of-two findings =='
aux-asset-lint $bad --max-kb 1 | select file rule detail | print

print '== aux-shot-accept --dry-run: destination does not exist yet =='
(aux-shot-accept $golden ($good | path join 'icon.png') --mkdir --dry-run) | to nuon | print

print '== aux-shot-accept: promote the candidate (creates one directory level) =='
(aux-shot-accept $golden ($good | path join 'icon.png') --mkdir) | to nuon | print

print '== aux-shot-accept --dry-run: already identical, so would_write is false =='
(aux-shot-accept $golden ($good | path join 'icon.png') --dry-run) | to nuon | print

print '== aux-shot-diff: needs ImageMagick, so skip cleanly when it is absent =='
let magick = (which magick | where { |row| not ($row.path | is-empty) })
if ($magick | is-empty) {
  print 'skipped: magick is not on PATH'
} else {
  aux-shot-diff $golden $golden --fuzz 0% | print
}

rm -rf $root
