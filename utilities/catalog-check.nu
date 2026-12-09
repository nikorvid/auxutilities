# Consistency checks between INDEX.md and the commands that are actually loaded.
#
# `tests/invariants_test.nu` used to inline a name-only signature comparison.
# This module is the real check: full kind/type/optionality/default comparison,
# a documented/loaded bijection, complete rows, duplicate exports, and a
# verified module column (the file must exist and declare the command).

use catalog.nu [aux-catalog]
use internal.nu [glob-root]

const utils_dir = (path self | path dirname)

# Normalise a type as written in INDEX or rendered by `scope commands`.
# `scope commands` reports a closure as `closure()`; INDEX writes `closure`.
def normalise-type [value: any] {
  if $value == null { return null }
  let text = ($value | into string | str trim | str replace --all ' ' '')
  if ($text | is-empty) { return null }
  $text | str replace --all 'closure()' 'closure'
}

# Defaults are compared by meaning, not spelling: `"nu"`/`nu`, `[a, b]`/`[a b]`.
def normalise-default [value: any] {
  if $value == null { return null }
  let text = (if (($value | describe) == 'string') { $value } else { $value | to nuon })
  $text
  | str replace --all '"' ''
  | str replace --all "'" ''
  | str replace --all ',' ' '
  | str replace --regex --all '\s+' ' '
  | str trim
}

# `rest` is everything after the first `:`. A default may itself contain `=`.
def doc-type [rest: string] {
  normalise-type ($rest | split row '=' | get 0 | str trim)
}

def doc-default [rest: string] {
  let chunks = ($rest | split row '=')
  if ($chunks | length) <= 1 { return null }
  normalise-default ($chunks | skip 1 | str join '=' | str trim)
}

# One INDEX parameter -> canonical {kind, name, type, optional, default}.
def doc-param [text: string] {
  let param = ($text | str trim)
  let is_named = ($param | str starts-with '--')
  let body = (if $is_named { $param | str substring 2.. } else { $param })

  # Rejoin after the first `:`: a type may contain `:` (record fields) and a
  # default may contain almost anything.
  let chunks = ($body | split row ':')
  let raw_name = ($chunks | get 0 | str trim)
  let rest = ($chunks | skip 1 | str join ':' | str trim)
  let has_type = (not ($rest | is-empty))
  let optional_mark = ($raw_name | str ends-with '?')
  let name = ($raw_name | str replace --regex '\?$' '' | str replace --all '_' '-')
  let is_rest = ($name | str starts-with '...')

  if $is_rest {
    # `...args` is a rest parameter: `scope commands` calls the kind `rest` and
    # omits the dots, and a rest parameter is always optional.
    {
      kind: 'rest'
      name: ($name | str replace --regex '^\.\.\.' '')
      type: (if $has_type { doc-type $rest } else { null })
      optional: true
      default: null
    }
  } else if $is_named and (not $has_type) {
    {kind: 'switch', name: $name, type: null, optional: true, default: null}
  } else if $is_named {
    {kind: 'named', name: $name, type: (doc-type $rest), optional: true, default: (doc-default $rest)}
  } else {
    let default = (if $has_type { doc-default $rest } else { null })
    {
      kind: 'positional'
      name: $name
      type: (if $has_type { doc-type $rest } else { null })
      # Nu sets is_optional for a defaulted positional too; match that rule.
      optional: ($optional_mark or ($default != null))
      default: $default
    }
  }
}

# Split a parameter list on top-level commas only, so `[a, b]` or
# `record<x: int, y: int>` in a type/default is not torn apart.
def split-top [text: string] {
  mut parts: list<string> = []
  mut current = ''
  mut depth = 0
  mut quote = ''
  for ch in ($text | split chars) {
    # A default such as `','` must not split the parameter list. Only the
    # quote character that opened the string may close it, so an apostrophe
    # inside a double-quoted default (or vice versa) stays literal.
    if ($quote | is-empty) {
      if $ch in ['"' "'"] { $quote = $ch }
    } else if $ch == $quote {
      $quote = ''
    }

    let quoted = (not ($quote | is-empty))
    if (not $quoted) and ($ch in ['[' '{' '(' '<']) { $depth += 1 }
    if (not $quoted) and ($ch in [']' '}' ')' '>']) and ($depth > 0) { $depth -= 1 }
    if (not $quoted) and ($depth == 0) and ($ch == ',') {
      $parts = ($parts | append $current)
      $current = ''
    } else {
      $current += $ch
    }
  }
  $parts | append $current
}

def doc-signature [signature: string] {
  let trimmed = ($signature | str trim)
  # Strip exactly one outer bracket pair. `str trim --right --char ']'` would
  # also eat the closing bracket of a list default (`= ["a" "b"]`).
  if not ($trimmed | str starts-with '[') or not ($trimmed | str ends-with ']') { return [] }
  let length = ($trimmed | str length)
  let inner = ($trimmed | str substring 1..<($length - 1))
  if ($inner | str trim | is-empty) { return [] }
  split-top $inner | where { |p| not ($p | str trim | is-empty) } | each { |p| doc-param $p }
}

# `scope commands` puts the *kind* in `parameter_type` and the *type* in
# `syntax_shape`; `signatures` is keyed by input type, so union the values.
def live-signature [cmd: record] {
  let sigs = $cmd.signatures
  let rec = (if ((($sigs | describe) | str starts-with 'table')) { $sigs | get 0 } else { $sigs })
  let keys = ($rec | columns)
  if ($keys | is-empty) { return [] }

  ($keys | each { |key| $rec | get $key } | flatten)
  | where { |p| $p.parameter_type in ['positional' 'named' 'switch' 'rest'] }
  # `signatures` is keyed by input type; the same parameter can be listed under
  # more than one key. Dedupe on kind + name so one parameter cannot appear
  # twice and fail a comparison against INDEX.
  | insert _dedupe_key { |p| $"($p.parameter_type)|($p.parameter_name)" }
  | uniq-by _dedupe_key
  | reject _dedupe_key
  | each { |p|
      {
        # A rest parameter is written `...name` in INDEX and `name` by `scope commands`.
        kind: (if $p.parameter_type == 'rest' { 'rest' } else { $p.parameter_type })
        name: ($p.parameter_name | str replace --all '_' '-')
        type: (normalise-type $p.syntax_shape)
        optional: (if $p.parameter_type == 'positional' { $p.is_optional } else { true })
        default: (normalise-default $p.parameter_default)
      }
    }
}

def row-findings [row: record] {
  let empty = (['command' 'module' 'signature' 'description']
    | where { |field| (($row | get $field) | str trim | is-empty) })
  if ($empty | is-empty) {
    []
  } else {
    let name = (if (($row.command | str trim | is-empty)) { '<unnamed>' } else { $row.command })
    [{check: 'row', command: $name, detail: ('empty fields: ' + ($empty | str join ', '))}]
  }
}

def signature-findings [row: record] {
  let hits = (scope commands | where name == $row.command)
  if ($hits | is-empty) {
    [{check: 'signature', command: $row.command, detail: 'not loaded'}]
  } else {
    let doc = (doc-signature $row.signature)
    let live = (live-signature ($hits | get 0))
    let doc_pos = ($doc | where kind == 'positional')
    let live_pos = ($live | where kind == 'positional')
    let doc_named = ($doc | where kind != 'positional' | sort-by name)
    let live_named = ($live | where kind != 'positional' | sort-by name)
    if ($doc_pos == $live_pos) and ($doc_named == $live_named) {
      []
    } else {
      [{
        check: 'signature'
        command: $row.command
        expected: ($doc | to nuon)
        actual: ($live | to nuon)
        detail: 'INDEX signature and live command differ'
      }]
    }
  }
}

# Commands a module file declares with `export def`, parsed from source so the
# module check can prove the INDEX row points at the file that defines it.
def declared-in [file: string] {
  open --raw $file
  | lines
  | where { |line| $line | str starts-with 'export def ' }
  | each { |line| $line | str replace --regex '^export def ([^\s\[]+).*$' '$1' }
}

# The INDEX `module` cell is a claim, not a label: the path must exist and the
# file must declare the command. A row with the right command and signature but
# the wrong module sends a reader to a file that does not contain it.
def module-findings [row: record] {
  if ($row.module | str trim | is-empty) { return [] }

  let repo = ($utils_dir | path dirname)
  let module = ($row.module | str trim | str replace --all '\' '/')
  let file = ($repo | path join $module)

  if not ($file | path exists) {
    [{check: 'module', command: $row.command, detail: $"module file not found: ($module)"}]
  } else if ($file | path type) != 'file' {
    [{check: 'module', command: $row.command, detail: $"module path is not a file: ($module)"}]
  } else if $row.command not-in (declared-in $file) {
    [{check: 'module', command: $row.command, detail: $"($module) does not declare ($row.command)"}]
  } else {
    []
  }
}

def duplicate-findings [] {
  # Escape the root before appending the wildcard: a repo path containing
  # `(x86)` or `[x]` is a wax group/character class if left raw, and the scan
  # would silently find no modules.
  let pattern = $"(glob-root $utils_dir)/*.nu"
  let files = (glob $pattern
    | where { |p| ($p | path parse).stem not-in ['mod' 'internal' '_template'] })

  let declared = ($files | each { |file|
      let module = (($file | path parse).stem)
      declared-in $file | each { |command| {command: $command, module: $module} }
    } | flatten)

  $declared
  | group-by command
  | transpose name rows
  | where { |group| ($group.rows | length) > 1 }
  | each { |group|
      {check: 'duplicate', command: $group.name, detail: ('exported by: ' + ($group.rows.module | str join ', '))}
    }
}

def bijection-findings [catalog: list<record>] {
  let documented = ($catalog | get command | sort)
  let live = (scope commands | where { |c| $c.name | str starts-with 'aux-' } | get name | sort)

  let missing = ($documented | where { |n| $n not-in $live }
    | each { |n| {check: 'bijection', command: $n, detail: 'documented in INDEX but not loaded'} })
  let extra = ($live | where { |n| $n not-in $documented }
    | each { |n| {check: 'bijection', command: $n, detail: 'loaded but not documented in INDEX'} })

  $missing ++ $extra
}

def raise-findings [findings: list<record>] {
  let shown = ($findings
    | first 5
    | each { |f| $"($f.check) ($f.command? | default ''): ($f.detail? | default '')" }
    | str join '; ')
  error make { msg: $"catalog check found ($findings | length) issue(s): ($shown)" }
}

# Check INDEX.md against the loaded commands.
#
# Returns one record per problem: `{check, command?, expected?, actual?, detail?}`.
# Raises with a summary unless --no-fail is passed.
#
# # Example
# > aux-catalog-check --no-fail
# []   # clean; drift yields one {check, command?, expected?, actual?, detail?} per finding
export def aux-catalog-check [--no-fail]: nothing -> list<record> {
  let catalog = (aux-catalog)

  let findings = (
    (bijection-findings $catalog)
    ++ ($catalog | each { |row| row-findings $row } | flatten)
    ++ ($catalog | each { |row| module-findings $row } | flatten)
    ++ (duplicate-findings)
    ++ ($catalog | each { |row| signature-findings $row } | flatten)
  )

  if ($findings | is-empty) { return [] }
  if not $no_fail { raise-findings $findings }
  $findings
}
