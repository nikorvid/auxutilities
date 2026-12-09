# Discover utilities from INDEX.md without hardcoding command names.

use internal.nu [open-text]

const index_md = (path self | path dirname | path join '..' 'INDEX.md')

# Intent words and short phrases an agent is likely to use, mapped to the
# commands that answer them. This lives here rather than in INDEX.md because it
# is search vocabulary, not documentation; a command can appear in many
# intents. Keep each set small — the point is to surface the two or three
# relevant commands, not the whole catalogue.
const intents = {
  # Process control
  kill: [aux-process-stop-name aux-process-stop-tree]
  close: [aux-process-stop-name aux-process-stop-tree]
  stop: [aux-process-stop-name aux-process-stop-tree]
  terminate: [aux-process-stop-name aux-process-stop-tree]
  taskkill: [aux-process-stop-name aux-process-stop-tree]
  restart: [aux-process-stop-name aux-process-stop-tree]
  # Process inspection
  process: [aux-process-find aux-process-tree aux-process-children aux-process-stop-name aux-process-stop-tree aux-webview-children]
  processes: [aux-process-find aux-process-tree aux-process-children aux-process-stop-name aux-process-stop-tree aux-webview-children]
  pid: [aux-process-find aux-process-tree aux-process-children]
  # Ports and servers
  port: [aux-port-check aux-wait-for-port]
  ports: [aux-port-check aux-wait-for-port]
  listening: [aux-port-check aux-wait-for-port]
  listen: [aux-port-check aux-wait-for-port]
  server: [aux-port-check aux-wait-for-port aux-process-find]
  serve: [aux-port-check aux-wait-for-port aux-process-find]
  up: [aux-port-check aux-wait-for-port]
  'is the port up': [aux-port-check aux-wait-for-port]
  # Code navigation: where is X used / defined
  callers: [aux-grep aux-file-excerpt]
  references: [aux-grep aux-file-excerpt aux-name-check]
  reference: [aux-grep aux-file-excerpt]
  usages: [aux-grep aux-file-excerpt]
  'where-used': [aux-grep aux-file-excerpt]
  'where used': [aux-grep aux-file-excerpt]
  'used by': [aux-grep aux-file-excerpt]
  definition: [aux-grep aux-file-excerpt]
  defined: [aux-grep aux-file-excerpt]
  declare: [aux-grep aux-file-excerpt]
  grep: [aux-grep aux-grep-count aux-file-excerpt]
  search: [aux-grep aux-grep-count aux-file-excerpt aux-find-command]
  find: [aux-grep aux-find-command aux-process-find]
  # Images and screenshots
  image: [aux-window-screenshot aux-shot-diff aux-shot-accept]
  images: [aux-window-screenshot aux-shot-diff aux-shot-accept]
  screenshot: [aux-window-screenshot aux-shot-diff aux-shot-accept]
  capture: [aux-window-screenshot]
  png: [aux-asset-lint aux-window-screenshot aux-shot-diff aux-shot-accept]
  # Dependencies, versions and environment
  dependency: [aux-deps-check aux-tool-check]
  dependencies: [aux-deps-check aux-tool-check]
  deps: [aux-deps-check aux-tool-check]
  tool: [aux-tool-check aux-deps-check]
  tools: [aux-tool-check aux-deps-check]
  version: [aux-semver-compare aux-deps-check]
  nu: [aux-deps-check aux-semver-compare aux-nu-check]
  secret: [aux-grep aux-file-excerpt]
  secrets: [aux-grep aux-file-excerpt]
  env: [aux-with-path aux-with-rust-env aux-rust-path]
  environment: [aux-with-path aux-with-rust-env aux-rust-path]
  # Windows and UI
  window: [aux-window-list aux-window-focus aux-window-screenshot aux-window-post]
  windows: [aux-window-list aux-window-focus aux-window-screenshot aux-window-post]
  dialog: [aux-dialog-list aux-dialog-accept]
  modal: [aux-dialog-list aux-dialog-accept]
  menu: [aux-menu-click]
  click: [aux-mouse-click aux-menu-click]
  # Git
  git: [aux-git-root aux-git-branch aux-git-changed aux-git-log]
  branch: [aux-git-branch]
  commit: [aux-git-log aux-git-changed]
  # Text, logs and assets
  backup: [aux-file-backup]
  crlf: [aux-file-normalize]
  'line ending': [aux-file-normalize]
  'line endings': [aux-file-normalize]
  normalize: [aux-file-normalize]
  log: [aux-log-parse aux-log-errors]
  logs: [aux-log-parse aux-log-errors]
  error: [aux-log-errors aux-log-parse]
  errors: [aux-log-errors aux-log-parse]
  asset: [aux-asset-lint]
  assets: [aux-asset-lint]
  lint: [aux-nu-check aux-asset-lint]
  # Catalogue itself
  catalog: [aux-catalog aux-find-command aux-catalog-check]
  index: [aux-catalog aux-catalog-check]
  'port check': [aux-port-check]
  # Running things: execute a program, time it, drive PowerShell
  run: [aux-run]
  exec: [aux-run]
  execute: [aux-run]
  invoke: [aux-run]
  spawn: [aux-run]
  subprocess: [aux-run]
  timing: [aux-time]
  benchmark: [aux-time]
  stopwatch: [aux-time]
  powershell: [aux-ps]
  pwsh: [aux-ps]
  ps1: [aux-ps]
  # Checking things: syntax, stale names, catalogue drift, doc samples
  syntax: [aux-nu-check]
  parse: [aux-nu-check]
  stale: [aux-name-check]
  rename: [aux-name-check]
  docs: [aux-doc-samples]
  documentation: [aux-doc-samples]
  markdown: [aux-doc-samples]
  samples: [aux-doc-samples]
  fences: [aux-doc-samples]
}

# Parse the command table into records.
#
# # Example
# > aux-catalog | where module == "utilities/git.nu" | get command
# [aux-git-root, aux-git-branch, aux-git-changed, aux-git-log]
export def aux-catalog [] {
  let text = (open-text $index_md)
  if $text == null {
    error make { msg: $"INDEX.md is not readable text: ($index_md)" }
  }

  $text
  | lines
  | where { |line| $line | str starts-with '| `aux-' }
  | each { |line|
      # Do not trim cells before rejoining: a description may contain a literal
      # `|`, and trimming each fragment would eat the spaces around it.
      let cells = ($line | split row '|' | skip 1 | drop 1)
      {
        command: ($cells | get 0 | str trim | str replace --all '`' '')
        module: ($cells | get 1 | str trim | str replace --all '`' '')
        signature: ($cells | get 2 | str trim | str replace --all '`' '')
        # Rejoin everything after the signature, then unescape markdown's `\|`.
        description: ($cells | skip 3 | str join '|' | str trim | str replace --all '\|' '|')
      }
    }
}

# Commands registered for one intent key, or [] when the key is unknown.
def lookup-intent [key: string] {
  if ($key in ($intents | columns)) { $intents | get $key } else { [] }
}

# Intent names for a query: the whole phrase if it is keyed, otherwise the
# union of the keyed words. Words are looked up as whole words only.
def intent-names [query: string] {
  let phrase = (lookup-intent $query)
  if not ($phrase | is-empty) { return $phrase }

  $query
  | split row ' '
  | where { |word| not ($word | is-empty) }
  | each { |word| lookup-intent $word }
  | flatten
  | uniq
}

# Words in a field, lowercased and split on anything that is not a letter or
# digit. Matrix: `port` must not match `Report`, so matching is on whole words.
def words [text: string] {
  $text
  | str lowercase
  | str replace --regex --all '[^a-z0-9]+' ' '
  | split row ' '
  | where { |word| not ($word | is-empty) }
}

def keyword-rows [rows: list<record>, query: string] {
  let wanted = (words $query)
  if ($wanted | is-empty) { return [] }

  $rows | where { |row|
    let haystack = (words ([$row.command $row.module $row.signature $row.description] | str join ' '))
    $wanted | all { |word| $word in $haystack }
  }
}

# Search commands. Precedence: exact command name, then an intent word or
# phrase, then a whole-word keyword match over command/module/signature/body.
#
# Always returns rows with the same shape as `aux-catalog`.
#
# # Example
# > aux-find-command port
export def aux-find-command [pattern: string] {
  let needle = (($pattern | str trim | str lowercase)
    | str replace --regex --all '\s+' ' '
    | str replace --regex --all '^\W+|\W+$' '')
  if ($needle | is-empty) { return [] }

  let rows = (aux-catalog)

  let exact = ($rows | where { |row| ($row.command | str lowercase) == $needle })
  if not ($exact | is-empty) { return $exact }

  let intent_names = (intent-names $needle)
  if not ($intent_names | is-empty) {
    # Keep the map's order: `run` must put aux-run first, not whichever row
    # INDEX.md happens to list first.
    let intent_rows = ($intent_names | each { |name|
        $rows | where { |row| $row.command == $name }
      } | flatten)
    # Fall through when the map only names commands that no longer exist.
    if not ($intent_rows | is-empty) { return $intent_rows }
  }

  keyword-rows $rows $needle
}
