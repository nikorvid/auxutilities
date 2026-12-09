# Process inspection and cleanup helpers.

use internal.nu [ps-exe win-exe]

const process_ps1 = (path self | path dirname | path join '..' 'scripts' 'process.ps1')

# Process names that must never be force-stopped by a name match.
const protected_names = [
  system
  "system idle process"
  registry
  smss
  csrss
  wininit
  winlogon
  services
  lsass
  svchost
  explorer
  "memory compression"
]

# The process table with command lines, from Win32_Process. `ps` has names and
# ppids but no command line, so this costs one PowerShell spawn.
def list-processes [] {
  let exe = (ps-exe)
  let result = (^$exe -NoProfile -ExecutionPolicy Bypass -File $process_ps1 -Action List | complete)
  if $result.exit_code != 0 {
    let why = (($result.stderr | default '') | str trim | lines | first | default null)
    error make { msg: $"process list failed: ($why)" }
  }
  ($result.stdout | str trim | from json)
}

# Compile a user regex, naming it when it is invalid.
def compile [pattern: string] {
  let pat = ('(?i)' + $pattern)
  try { '' =~ $pat } catch { error make { msg: $"invalid regex: ($pattern)" } }
  $pat
}

# This process and every ancestor, so a name match can never kill the caller.
def ancestor-pids [] {
  let snapshot = (ps | select pid ppid)
  mut chain: list<int> = []
  mut current: any = ($nu.pid)

  while ($current != null) and (($chain | length) < 64) {
    $chain = ($chain | append $current)
    let row = ($snapshot | where pid == $current)
    if ($row | is-empty) { break }
    let next = ($row.0.ppid)
    if $next == $current { break }
    $current = $next
  }
  $chain
}

# True for OS-critical processes that must not be force-stopped.
#
# Containment, not equality: `aux-process-stop-name` takes a regex, so the
# pattern `svchost` also matches `SMSvcHost.exe`, which is critical but is not
# spelled like any entry. Equality let that substring match past the blocklist,
# and a test only caught it on a runner that actually hosts SMSvcHost.
def is-protected [name: any] {
  let normalised = (($name | default '') | str lowercase | str replace --regex '\.exe$' '')
  ($protected_names | any { |critical| ($normalised | str contains $critical) })
}

# Reject a name pattern that would match everything.
def validate-name [name: string] {
  let trimmed = ($name | str trim)
  if ($trimmed | is-empty) {
    error make { msg: 'process name must not be empty' }
  }
  if $trimmed in ['.*' '^' '.' '^.*$' '*' '\w*'] {
    error make { msg: $"refusing a pattern that matches every process: ($name)" }
  }
  # A blocklist of spellings is not enough: `.+`, `.*$`, `\w+`, `[a-z]+` and
  # friends also match every process, and this command ends in taskkill. Test
  # the property against the live table instead of guessing at syntactic forms.
  let pat = (compile $trimmed)
  let names = (ps | get name | compact)
  if (($names | length) >= 5) and ($names | all { |n| $n =~ $pat }) {
    error make { msg: $"refusing a pattern that matches every process: ($name)" }
  }
}

# Find processes by name and/or command line, as
# {pid, ppid, name, cmdline, started} records. Both patterns are
# case-insensitive regexes matched anywhere in the text; with neither argument
# this lists everything.
#
# Without --cmdline this uses Nushell's native `ps` (fast, no child process);
# `cmdline` and `started` are then null. Command-line matching goes through
# Win32_Process, which costs one PowerShell call.
#
# # Example
# > aux-process-find venus | get pid
# > aux-process-find nu --cmdline mcp
export def aux-process-find [name?: string, --cmdline: string] {
  let has_name = ($name != null and $name != '')
  let pat = (if $has_name { compile $name } else { null })

  # Fast path: name only, straight from `ps`.
  if $cmdline == null {
    let rows = (ps | select pid ppid name)
    let filtered = (if $pat == null {
        $rows
      } else {
        $rows | where { |p| ($p.name | default '') =~ $pat }
      })
    return ($filtered | insert cmdline null | insert started null | sort-by pid)
  }

  let cpat = (compile $cmdline)
  mut found = (list-processes)
  if $pat != null {
    $found = ($found | where { |p| ($p.name | default '') =~ $pat })
  }
  $found
  | where { |p| ($p.cmdline | default '') =~ $cpat }
  | sort-by pid
}

# Force-stop every process whose name matches a case-insensitive regex.
#
# Refuses an empty or match-everything pattern, never targets this process or
# its ancestors, and skips OS-critical names. Returns
# `{matched, stopped, blocked}` so "nothing matched" is distinguishable from
# "everything stopped". Pass --dry-run to see the plan without killing.
#
# # Example
# > aux-process-stop-name venus --tree
export def aux-process-stop-name [name: string, --tree, --dry-run] {
  validate-name $name

  let targets = (aux-process-find $name)
  let self = (ancestor-pids)
  let blocked = ($targets | where { |p| ($p.pid in $self) or (is-protected $p.name) })
  let allowed = ($targets | where { |p| not (($p.pid in $self) or (is-protected $p.name)) })

  if $dry_run {
    return {matched: ($targets | length), stopped: [], blocked: $blocked, would_stop: $allowed}
  }

  let exe = (win-exe 'taskkill.exe')
  let extra = (if $tree { ['/T'] } else { [] })

  # A pid can be recycled between the listing and the kill. Re-check the name
  # from one fresh snapshot so a reused pid is skipped instead of force-killed.
  let live = (ps | select pid name)

  let stopped = ($allowed | each { |p|
    let same = ((($live | where pid == $p.pid) | where name == $p.name) | length) > 0
    if not $same {
      {
        pid: $p.pid
        name: $p.name
        ok: false
        detail: "skipped: pid was reused or the process exited"
      }
    } else {
      let result = (^$exe /PID $p.pid /F ...$extra | complete)
      let why = (($result.stderr | default '') | str trim | lines | first | default null)
      {
        pid: $p.pid
        name: $p.name
        ok: ($result.exit_code == 0)
        detail: (if $why == null { "" } else { $why })
      }
    }
  })

  {matched: ($targets | length), stopped: $stopped, blocked: $blocked}
}

# Direct children of a pid.
#
# # Example
# > aux-process-children 1234
# [{pid: 5678, ppid: 1234, name: "conhost.exe"}, ...]
export def aux-process-children [pid: int] {
  ps | where ppid == $pid | select pid ppid name
}

# All descendants of a pid (not the pid itself), from one process snapshot.
def descendants-from [snapshot: any, pid: int] {
  mut found: list<int> = []
  mut frontier: list<int> = [$pid]

  while not ($frontier | is-empty) {
    let ids = ($snapshot | where ppid in $frontier | get pid)
    # A recycled ppid can point back into the tree; expand only unseen pids so a
    # cycle cannot spin here forever.
    let fresh = ($ids | where { |id| $id not-in $found })
    $found ++= $fresh
    $frontier = $fresh
  }
  $found
}

# All descendants of a pid (not the pid itself).
#
# # Example
# > aux-process-tree 1234
# [5678, 5679, 5680]
export def aux-process-tree [pid: int] {
  # One snapshot, then breadth-first: re-reading the table per level is O(depth).
  let snapshot = (ps | select pid ppid)
  descendants-from $snapshot $pid
}

# Count WebView2 child processes under a pid — a quick load signal.
#
# Direct children count too: the match is on each process's own `pid` being in
# the descendant set, not on its parent being a descendant. The name match is
# case-insensitive.
#
# # Example
# > aux-webview-children 1234
# 6   # 0 means the WebView2 renderer never started
export def aux-webview-children [pid: int] {
  let snapshot = (ps | select pid ppid name)
  let descendants = (descendants-from $snapshot $pid)
  if ($descendants | is-empty) {
    return 0
  }
  ($snapshot | where pid in $descendants and name =~ '(?i)msedgewebview2' | length)
}

# Stop a process and all its descendants on Windows.
#
# Refuses pid 0-4, this process and its ancestors, and OS-critical names.
# Returns `{pid, name, tree, stopped}`; taskkill's own stderr is surfaced.
# Pass --dry-run to see the tree without killing.
#
# # Example
# > aux-process-stop-tree 1234
export def aux-process-stop-tree [pid: int, --dry-run] {
  if $pid <= 4 {
    error make { msg: $"refusing to stop pid ($pid)" }
  }
  if $pid in (ancestor-pids) {
    error make { msg: $"refusing to stop pid ($pid): it is this process or an ancestor" }
  }

  let row = (ps | where pid == $pid)
  let name = (if ($row | is-empty) { null } else { $row.0.name })
  if $name != null and (is-protected $name) {
    error make { msg: $"refusing to stop a protected process: ($name)" }
  }

  let tree = (aux-process-tree $pid)
  if $dry_run {
    return {pid: $pid, name: $name, tree: $tree, stopped: false}
  }

  let exe = (win-exe 'taskkill.exe')
  let result = (^$exe /PID $pid /T /F | complete)
  if $result.exit_code != 0 {
    let why = (($result.stderr | default '') | str trim)
    error make {
      msg: (if ($why | is-empty) { $"taskkill exited ($result.exit_code)" } else { $why })
    }
  }
  {pid: $pid, name: $name, tree: $tree, stopped: true}
}
