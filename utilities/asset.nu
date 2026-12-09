# Asset pipeline linting.

use internal.nu [glob-root prune-dirs]

const asset_extensions = [png jpg jpeg webp ogg wav mp3 flac gltf glb fbx obj ttf otf woff2]

const skip_extensions = [
  gd cs cpp c h hpp d nu ps1 py
  md txt json yaml yml toml cfg ini xml
  js ts tsx jsx css html svg map
  tscn tres godot import lock log gitignore meta tmp bak
]

const png_magic = 0x[89504E470D0A1A0A]
const ihdr_magic = 0x[49484452]
const iend_magic = 0x[49454E44AE426082]

# Read a PNG's IHDR dimensions, or null when the file is not a usable PNG.
def png-dimensions [path: string] {
  let raw = (open --raw $path)

  # A 0-byte file, or a text file named *.png, comes back as a string — which
  # has no `bytes` operations. Report it as unreadable instead of crashing.
  if ($raw | describe) != 'binary' { return null }
  let total = ($raw | bytes length)
  if $total < 33 { return null }
  if (($raw | bytes at 0..7) != $png_magic) { return null }
  if (($raw | bytes at 12..15) != $ihdr_magic) { return null }

  # A complete PNG ends with the fixed IEND chunk type + CRC. A header-only
  # file (or one truncated before IEND) has dimensions but is not usable.
  if (($raw | bytes at (($total - 8)..($total - 1))) != $iend_magic) { return null }

  let width = ($raw | bytes at 16..19 | bytes reverse | into int)
  let height = ($raw | bytes at 20..23 | bytes reverse | into int)
  if $width <= 0 or $height <= 0 { return null }

  {width: $width, height: $height}
}

# Every issue found in one file, as `{file, rule, detail}` records.
def lint-file [entry: record, max_kb: int] {
  let name = ($entry.name | path basename)
  let parsed = ($name | path parse)
  let ext = ($parsed.extension | str lowercase)
  if (($ext | is-empty) or ($ext in $skip_extensions)) {
    return []
  }

  mut issues: list = []

  if not ($parsed.stem =~ '^[a-z0-9][a-z0-9._-]*$') {
    $issues = ($issues ++ [{
      file: $entry.name
      rule: "naming"
      detail: "stem must start alphanumeric and use only lowercase [a-z0-9._-]"
    }])
  }

  if not ($ext in $asset_extensions) {
    $issues = ($issues ++ [{
      file: $entry.name
      rule: "extension"
      detail: $"($ext) is not an allowed asset extension"
    }])
  }

  let budget = ($max_kb * 1024)
  if $entry.size > $budget {
    $issues = ($issues ++ [{
      file: $entry.name
      rule: "size"
      detail: $"($entry.size) bytes exceeds ($max_kb) KB"
    }])
  }

  if $ext == "png" {
    let dims = (png-dimensions $entry.name)
    if $dims == null {
      $issues = ($issues ++ [{
        file: $entry.name
        rule: "png"
        detail: "not a readable PNG"
      }])
    } else {
      let width_ok = ((($dims.width) | bits and (($dims.width) - 1)) == 0)
      let height_ok = ((($dims.height) | bits and (($dims.height) - 1)) == 0)
      if not ($width_ok and $height_ok) {
        $issues = ($issues ++ [{
          file: $entry.name
          rule: "power-of-two"
          detail: $"($dims.width)x($dims.height)"
        }])
      }
    }
  }

  $issues
}

# Lint an asset directory: naming, extension allowlist, size budget, and
# power-of-two PNG dimensions.
#
# Point it at an art/audio folder rather than a project root; source and
# documentation extensions are skipped automatically, and node_modules/.git
# are pruned. An empty result means the directory is clean. A directory that
# cannot be read raises rather than reporting clean.
#
# # Example
# > aux-asset-lint assets --max-kb 2048
export def aux-asset-lint [dir?: string, --max-kb: int = 4096] {
  let root = (($dir | default $env.PWD) | path expand)
  if not ($root | path exists) {
    error make { msg: $"no such directory: ($root)" }
  }
  if ($root | path type) != 'dir' {
    error make { msg: $"not a directory: ($root)" }
  }

  let pattern = $"(glob-root $root)/**/*"

  # One cheap pass over the walk: drop files the linter ignores (empty or
  # skipped extension) and anything under a hidden directory. Two glob
  # exclusions cannot express this: `**/.*/**` also drops a hidden *file*,
  # which the linter has always reported on.
  # A walk that fails must not look like a clean tree: `do -i` here would turn
  # an unreadable root into "0 issues". The root itself is validated above, so a
  # glob failure is a real error and names the directory being walked.
  let walked = (try {
      glob $pattern --exclude (prune-dirs)
    } catch { |err|
      error make { msg: $"could not walk ($root): ($err.msg)" }
    })

  let candidates = ($walked
    | where { |p|
        let rel = ($p | path relative-to $root)
        let ext = ((($rel | path parse).extension) | default '' | str lowercase)
        (not ($ext | is-empty)) and (not ($ext in $skip_extensions)) and (not (($rel | path dirname) =~ '(^|[\\/])\.'))
      })

  # Only the survivors are stat'ed: the stat is ~0.3 ms and used to run on
  # every file in the tree, most of which the linter skips on extension alone.
  $candidates
  | par-each --keep-order { |path|
      try {
        # A directory can carry an asset extension; only a real file is linted.
        if ($path | path type) != 'file' {
          []
        } else {
          lint-file {name: $path, size: ((ls $path | get 0.size) | into int)} $max_kb
        }
      } catch { |err|
        # A file that cannot be read is a finding, not a reason to abandon the
        # rest of the tree. The bare `$err.msg` can be "I/O error", which names
        # nothing, so the detail says what was attempted.
        print -e $"aux-asset-lint: skipped ($path): ($err.msg)"
        [{file: $path, rule: "unreadable", detail: $"could not read: ($err.msg | default 'unknown error')"}]
      }
    }
  | flatten
  | sort-by file rule
}
