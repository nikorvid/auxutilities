#!/usr/bin/env nu

# visual.nu — screenshot a window, diff against a baseline, accept a new one.
#
# Copy a line into a REPL, or run the whole file. The live part only reports
# whether magick is available, so it never captures or clicks anything.
#     nu snippets/visual.nu
#
# Lines containing <placeholders> are commented out: edit, then uncomment.
#
# The commands come from ../mod.nu. In a bare REPL:
#     use C:\workspace2\auxutilities\mod.nu *

use ../mod.nu *

# ============================================================
# --- 1. find the window, get its hwnd
# ============================================================
# Visible top-level windows only, unless --all.
# aux-window-list <pid>
# aux-window-list <pid> | where title =~ '<title-regex>' | get hwnd
aux-window-list | select hwnd pid title | first 3

# ============================================================
# --- 2. screenshot it
# ============================================================
# DWM extended frame bounds: the shadow is excluded, so neighbouring windows do
# not leak in. A minimised window is refused rather than captured as garbage.
# aux-window-screenshot <hwnd> <path/to/shot.png>

# ============================================================
# --- 3. diff against the baseline
# ============================================================
# `changed` is true when any pixel differs; `pixels` is the count. --fuzz takes
# an ImageMagick percentage.
# aux-shot-diff <baseline.png> <candidate.png> --fuzz 1%
# aux-shot-diff <baseline.png> <candidate.png> | get changed

# ============================================================
# --- 4. accept a new baseline, deliberately
# ============================================================
# Dry run first: reports the absolute paths and whether a write is needed. It
# refuses an empty candidate, a .png that is not a PNG, and candidate == baseline.
# aux-shot-accept <baseline.png> <candidate.png> --dry-run
# aux-shot-accept <baseline.png> <candidate.png>
# aux-shot-accept assets/baseline.png shot.png --mkdir   # creates one level

# Live capability check; nothing is captured.
let shot = (aux-deps-check --only [screenshot])
if $shot.ready {
  print "magick found: aux-shot-diff is available"
} else {
  print "magick missing: capture and accept still work, diff does not"
}

# Notes:
# - Baselines only compare across the same renderer and GPU; a headless engine
#   with a dummy renderer cannot screenshot at all.
# - Treat accepting a new golden image as a reviewed step, not a retry.
