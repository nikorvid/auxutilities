# Project and toolchain discovery helpers.

# Walk up from `path` until `marker` exists. Returns null when it never does.
#
# # Example
# > aux-project-root "INDEX.md"
# C:\workspace2\auxutilities
export def aux-project-root [marker: string = ".git", path?: string] {
  mut dir = (($path | default $env.PWD) | path expand)
  loop {
    if (($dir | path join $marker) | path exists) {
      return $dir
    }
    let parent = ($dir | path dirname)
    if $parent == $dir {
      return null
    }
    $dir = $parent
  }
}

# Report which development tools are resolvable as external programs.
#
# A missing tool is reported as `found: false`, never an error — that is the
# whole point of the command.
#
# # Example
# > aux-tool-check --tools [git cargo dmd]
export def aux-tool-check [
  --tools: list<string> = ["nu" "git" "cargo" "dmd" "gcc" "powershell" "winget"]
] {
  $tools | each { |tool|
    let hits = (which $tool)
    let external = ($hits | where { |row| not ($row.path | is-empty) })
    {
      tool: $tool
      found: (not ($hits | is-empty))
      external: (not ($external | is-empty))
      path: (if ($external | is-empty) { "" } else { $external.0.path })
    }
  }
}
