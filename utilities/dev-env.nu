# Build-environment helpers for Rust work on this machine.

const ucrt_bin = 'C:\msys64\ucrt64\bin'

# Path to MSYS2's UCRT toolchain, which supplies the GNU linker.
#
# # Example
# > aux-rust-path
# C:\msys64\ucrt64\bin
export def aux-rust-path [] {
  if ($ucrt_bin | path exists) {
    $ucrt_bin
  } else {
    error make { msg: $"MSYS2 UCRT bin not found at ($ucrt_bin)" }
  }
}

# Run a closure with one or more directories prepended to PATH.
# Takes a single path or a list; every entry must be an existing directory.
#
# # Example
# > aux-with-path 'C:\msys64\ucrt64\bin' { ^cargo build }
# > aux-with-path ['C:\a\bin' 'C:\b\bin'] { ^dub build }
export def aux-with-path [dirs: any, closure: closure] {
  let list = (if (($dirs | describe) | str starts-with 'list') { $dirs } else { [$dirs] })

  for dir in $list {
    if not ($dir | path exists) {
      error make { msg: $"not a path: ($dir)" }
    }
    if ($dir | path type) != 'dir' {
      error make { msg: $"not a directory: ($dir)" }
    }
  }

  with-env { PATH: ($list ++ $env.PATH) } {
    do $closure
  }
}

# Run a closure with the UCRT toolchain prepended to PATH.
#
# # Example
# > aux-with-rust-env { ^cargo build }
export def aux-with-rust-env [closure: closure] {
  aux-with-path (aux-rust-path) $closure
}
