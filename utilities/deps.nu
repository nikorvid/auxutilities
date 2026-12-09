# Dependency checks for the external tools auxutilities relies on.

const coreutils_commands = ["cat" "find" "grep" "ls" "sort" "tee"]

# Is the named program resolvable as an external executable?
#
# `which` also reports Nushell built-ins, so filter to rows with a real path.
def is-external [command: string]: nothing -> bool {
  let hits = (which $command | where { |row| not ($row.path | is-empty) })
  not ($hits | is-empty)
}

# Check whether Coreutils for Windows is available.
#
# # Example
# > aux-deps-check
# # => {coreutils_manager: false, missing_commands: [...], ready: false, ...}
export def aux-deps-check []: nothing -> record {
  let manager = (is-external "coreutils-manager")
  let missing = ($coreutils_commands | where { |cmd| not (is-external $cmd) })

  {
    coreutils_manager: $manager
    missing_commands: $missing
    ready: ($manager or ($missing | is-empty))
    install_hint: "winget install Microsoft.Coreutils"
  }
}
