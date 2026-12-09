# Git helpers for repositories on this machine.

# Absolute root of a git repository. Falls back to the git dir for a bare repo,
# which has no work tree.
#
# # Example
# > aux-git-root
# C:\workspace2\auxutilities
export def aux-git-root [path?: string] {
  let target = ($path | default $env.PWD)
  let result = (^git -C $target rev-parse --show-toplevel | complete)
  if $result.exit_code == 0 {
    return ($result.stdout | str trim)
  }
  let bare = (^git -C $target rev-parse --absolute-git-dir | complete)
  if $bare.exit_code != 0 {
    error make { msg: ($result.stderr | str trim) }
  }
  ($bare.stdout | str trim)
}

# Current branch name. Empty on a detached HEAD.
#
# # Example
# > aux-git-branch
# main
export def aux-git-branch [path?: string] {
  let target = ($path | default $env.PWD)
  let result = (^git -C $target branch --show-current | complete)
  if $result.exit_code != 0 {
    error make { msg: ($result.stderr | str trim) }
  }
  ($result.stdout | str trim)
}

# NUL-separated fields. Git terminates the stream with a trailing NUL, which
# shows up as one empty field; callers skip it.
def z-fields [text: string] {
  $text | split row "\u{0}"
}

# A single-letter status plus whether the change is staged.
def classify [xy: string] {
  let index = ($xy | str substring 0..0)
  # Unmerged entries (UU, AA, DD, AU, UA, DU, UD) are conflicts, not staged
  # changes waiting to be committed.
  let unmerged = (($xy | str contains 'U') or ($xy in ['AA' 'DD']))
  {
    status: ($xy | str trim)
    staged: ((not $unmerged) and ($index not-in [' ' '?']))
  }
}

# Changed files as `{status, staged, file, old}` records.
#
# Parsed from `git status --porcelain=v1 -z`, so paths are raw UTF-8 — no
# quoting, no octal escapes, and spaces or non-ASCII names survive intact.
# `old` is set for renames and copies. With --staged the list comes from
# `git diff --cached --name-status -z` instead.
#
# # Example
# > aux-git-changed
# [{status: "M", staged: true, file: "src/main.d", old: null}, ...]
export def aux-git-changed [path?: string, --staged] {
  let target = ($path | default $env.PWD)
  let args = (if $staged {
      ['diff' '--cached' '--name-status' '-z']
    } else {
      ['status' '--porcelain=v1' '-z']
    })
  let result = (^git -C $target ...$args | complete)
  if $result.exit_code != 0 {
    error make { msg: ($result.stderr | str trim) }
  }

  let fields = (z-fields $result.stdout)
  mut out = []
  mut i = 0
  let count = ($fields | length)

  while $i < $count {
    let head = ($fields | get $i)
    $i = $i + 1
    if ($head | str trim | is-empty) { continue }

    if $staged {
      # name-status -z: STATUS \0 path \0   (R/C: STATUS \0 old \0 new \0)
      let letter = ($head | str substring 0..0)
      let first = ($fields | get $i)
      $i = $i + 1
      if $letter in ['R' 'C'] {
        let new = ($fields | get $i)
        $i = $i + 1
        $out = ($out ++ [{status: $letter, staged: true, file: $new, old: $first}])
      } else {
        $out = ($out ++ [{status: $letter, staged: true, file: $first, old: null}])
      }
    } else {
      # porcelain -z: XY SP path \0     (R/C: XY SP new \0 old \0)
      if ($head | str length) < 3 { continue }
      let xy = ($head | str substring 0..1)
      let file = ($head | str substring 3..)
      let flags = (classify $xy)
      let letter = ($xy | str substring 0..0)
      if $letter in ['R' 'C'] {
        let old = ($fields | get $i)
        $i = $i + 1
        $out = ($out ++ [{status: $flags.status, staged: $flags.staged, file: $file, old: $old}])
      } else {
        $out = ($out ++ [{status: $flags.status, staged: $flags.staged, file: $file, old: null}])
      }
    }
  }
  $out
}

# Recent commits as `{hash, subject}` records.
#
# # Example
# > aux-git-log --count 3
# [{hash: "955c4ba", subject: "Add port helpers"}, ...]
export def aux-git-log [path?: string, --count: int = 5] {
  let target = ($path | default $env.PWD)
  if $count < 1 {
    error make { msg: $"--count must be >= 1, got ($count)" }
  }
  let result = (^git -C $target log -n $count --pretty=format:%h%x09%s | complete)
  if $result.exit_code != 0 {
    error make { msg: ($result.stderr | str trim) }
  }
  $result.stdout
  | lines
  | where { |line| not ($line | str trim | is-empty) }
  | parse --regex '^(?<hash>\S+)\t(?<subject>.*)$'
}
