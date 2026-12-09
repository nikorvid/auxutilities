# Visual regression helpers. The diff needs ImageMagick's `magick`.

use internal.nu [copy-verified parse-magick-ae]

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
  # Validate the arguments before checking for the tool: "image not found" is
  # more useful than "magick not found" when the path is the actual problem.
  for target in [$baseline $candidate] {
    if not ($target | path exists) {
      error make { msg: $"image not found: ($target)" }
    }
    if ($target | path type) != 'file' {
      error make { msg: $"not a file: ($target)" }
    }
  }

  require-magick

  let result = (^magick compare -metric AE -fuzz $fuzz $baseline $candidate null: | complete)
  if $result.exit_code > 1 {
    let why = ($result.stderr | str trim)
    error make {
      msg: (if ($why | is-empty) {
          $"magick compare failed: exit code ($result.exit_code), ($baseline) vs ($candidate)"
        } else {
          $"($why) — ($baseline) vs ($candidate)"
        })
    }
  }

  # `magick compare` writes the count to stderr. If nothing parses, the
  # comparison failed; reporting `changed: false` here would hide a regression.
  let report = ($result.stderr | str trim)
  let pixels = (parse-magick-ae $report)
  if $pixels == null {
    error make { msg: $"magick compare produced no pixel count for ($baseline) vs ($candidate): ($report)" }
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
# Refuses an empty or unreadable candidate, a `.png` that is not a PNG, a
# candidate that is the baseline itself, and a baseline path ending in a
# separator, so a broken capture can never destroy the golden image. Returns
# `{baseline, candidate, bytes}` with absolute paths.
#
# The destination directory is never created silently: a missing parent raises
# and asks for `--mkdir`, which creates exactly one level. `--dry-run` returns
# `{baseline, candidate, would_write}` and writes nothing.
#
# # Example
# > aux-shot-accept baseline.png candidate.png
# > aux-shot-accept assets/baseline.png shot.png --mkdir --dry-run
export def aux-shot-accept [baseline: string, candidate: string, --mkdir, --dry-run] {
  if (($baseline | str ends-with '/') or ($baseline | str ends-with '\')) {
    error make { msg: $"baseline must name a file, not a directory: ($baseline)" }
  }

  let candidate_abs = ($candidate | path expand)
  if not ($candidate_abs | path exists) {
    error make { msg: $"candidate not found: ($candidate_abs)" }
  }
  if ($candidate_abs | path type) != 'file' {
    error make { msg: $"candidate is not a file: ($candidate_abs)" }
  }

  let size = ((ls $candidate_abs | get 0.size) | into int)
  if $size == 0 {
    error make { msg: $"candidate is empty: ($candidate_abs)" }
  }

  let baseline_abs = ($baseline | path expand)
  if $candidate_abs == $baseline_abs {
    error make { msg: "candidate and baseline are the same file" }
  }
  if ($baseline_abs | path exists) and (($baseline_abs | path type) != 'file') {
    error make { msg: $"baseline exists and is not a file: ($baseline_abs)" }
  }

  if (($candidate_abs | path parse).extension | str lowercase) == 'png' {
    let png = (try {
        is-png $candidate_abs
      } catch { |err|
        error make { msg: $"candidate could not be read: ($candidate_abs): ($err.msg)" }
      })
    if not $png {
      error make { msg: $"candidate is not a PNG: ($candidate_abs)" }
    }
  }

  let parent = ($baseline_abs | path dirname)
  let parent_exists = ($parent | path exists)
  let grandparent = ($parent | path dirname)
  let would_write = (if not ($baseline_abs | path exists) {
      true
    } else {
      # A baseline that cannot be read must not be reported as "no write needed".
      let same = (try {
          (open --raw $baseline_abs) == (open --raw $candidate_abs)
        } catch { |err|
          error make { msg: $"could not compare ($baseline_abs) and ($candidate_abs): ($err.msg)" }
        })
      not $same
    })

  # Validate the destination plan before either writing or returning a dry run.
  if not $parent_exists {
    if not $mkdir {
      error make { msg: $"destination directory does not exist: ($parent); pass --mkdir to create it" }
    }
    if not ($grandparent | path exists) {
      error make {
        msg: $"cannot create ($parent): ($grandparent) does not exist \(--mkdir creates one level only\)"
      }
    }
  }

  if $dry_run {
    return {baseline: $baseline_abs, candidate: $candidate_abs, would_write: $would_write}
  }

  if not $parent_exists {
    mkdir $parent
    # `mkdir` reports nothing when it cannot create the directory; without this
    # check the failure would surface later as a confusing copy error.
    if not ($parent | path exists) {
      error make { msg: $"could not create destination directory: ($parent)" }
    }
  }

  # `cp` reports nothing on a refused write, so a read-only baseline would look
  # accepted while staying untouched.
  let bytes = (copy-verified $candidate_abs $baseline_abs)
  {
    baseline: $baseline_abs
    candidate: $candidate_abs
    bytes: $bytes
  }
}
