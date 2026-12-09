# Visual regression helpers. The diff needs ImageMagick's `magick`.

use internal.nu [copy-verified]

const png_magic = 0x[89504E470D0A1A0A]

def require-magick [] {
  let external = (which magick | where { |row| not ($row.path | is-empty) })
  if ($external | is-empty) {
    error make {
      msg: "magick not found — install ImageMagick (winget install ImageMagick.ImageMagick.Q16-HDRI) and put it on PATH"
    }
  }
}

# True when the file starts with the PNG signature.
def is-png [path: string] {
  let head = (open --raw $path | bytes at 0..7)
  $head == $png_magic
}

# Count the pixels that differ between two images.
#
# `--fuzz` is an ImageMagick percentage such as `1%`. `magick compare` exits 1
# when the images differ, which is a result rather than a failure; any other
# non-zero exit means the comparison itself failed and is raised.
#
# # Example
# > aux-shot-diff baseline.png candidate.png --fuzz 1%
export def aux-shot-diff [
  baseline: string
  candidate: string
  --fuzz: string = "0%"
] {
  require-magick
  for target in [$baseline $candidate] {
    if not ($target | path exists) {
      error make { msg: $"image not found: ($target)" }
    }
  }

  let result = (^magick compare -metric AE -fuzz $fuzz $baseline $candidate null: | complete)
  if $result.exit_code > 1 {
    let why = ($result.stderr | str trim)
    error make {
      msg: (if ($why | is-empty) { $"magick compare failed (exit ($result.exit_code))" } else { $why })
    }
  }

  # `magick compare` writes the count to stderr. If it is not a number the
  # comparison failed; reporting `changed: false` here would hide a regression.
  let pixels = (try { $result.stderr | str trim | into int } catch { null })
  if $pixels == null {
    error make { msg: $"magick compare produced no pixel count: ($result.stderr | str trim)" }
  }

  {
    baseline: $baseline
    candidate: $candidate
    fuzz: $fuzz
    pixels: $pixels
    changed: ($pixels > 0)
  }
}

# Promote the candidate image to the new baseline.
#
# Refuses an empty or unreadable candidate, and refuses to copy a file onto
# itself, so a broken capture can never destroy the golden image.
#
# # Example
# > aux-shot-accept baseline.png candidate.png
export def aux-shot-accept [baseline: string, candidate: string] {
  if not ($candidate | path exists) {
    error make { msg: $"candidate not found: ($candidate)" }
  }
  if ($candidate | path type) != 'file' {
    error make { msg: $"candidate is not a file: ($candidate)" }
  }

  let size = ((ls $candidate | get 0.size) | into int)
  if $size == 0 {
    error make { msg: $"candidate is empty: ($candidate)" }
  }

  if ($candidate | path expand) == ($baseline | path expand) {
    error make { msg: "candidate and baseline are the same file" }
  }

  if (($candidate | path parse).extension | str lowercase) == 'png' and not (is-png $candidate) {
    error make { msg: $"candidate is not a PNG: ($candidate)" }
  }

  let parent = ($baseline | path dirname)
  if not ($parent | path exists) {
    mkdir $parent
  }
  # `cp` reports nothing on a refused write, so a read-only baseline would look
  # accepted while staying untouched.
  let bytes = (copy-verified $candidate $baseline)
  {
    baseline: $baseline
    candidate: $candidate
    bytes: $bytes
  }
}
