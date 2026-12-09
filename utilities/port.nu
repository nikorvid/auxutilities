# Socket inspection built on `netstat -ano`.
#
# `netstat` is a single ~20ms process and covers TCP and UDP, so it beats a
# PowerShell `Get-NetTCPConnection` call per port.

use internal.nu [win-exe]

# socket rows as {proto, local, foreign, pid}.
#
# Parsed positionally — proto, local, foreign, and pid-is-always-last — so a
# localised or multi-word state column cannot break (or crash) the parse.
# A failed `netstat` raises instead of looking like "nothing is listening".
def socket-rows [] {
  let exe = (win-exe 'netstat.exe')
  let result = (^$exe -ano | complete)
  if $result.exit_code != 0 {
    let why = ($result.stderr | str trim)
    error make {
      msg: (if ($why | is-empty) { $"netstat failed (exit ($result.exit_code))" } else { $"netstat failed: ($why)" })
    }
  }

  let rows = (
    $result.stdout
    | lines
    | each { |line| $line | str trim }
    | where { |line| not ($line | is-empty) }
    | each { |line|
        let f = ($line | split row -r '\s+')
        if ($f | length) < 4 {
          null
        } else {
          let proto = ($f.0 | str uppercase)
          let pid = ($f | last)
          # `into int` on anything but digits is a hard error, so reject the row
          # rather than crash the whole table on an unexpected line.
          if ($proto not-in ['TCP' 'UDP']) or ($pid !~ '^\d+$') {
            null
          } else {
            {
              proto: $proto
              local: $f.1
              foreign: $f.2
              pid: ($pid | into int)
            }
          }
        }
      }
    | compact
  )

  # An exit-0 netstat that parses to nothing (a stub, a wrapper, output this
  # parser does not recognise) would make every port look free — a failure
  # reported as a benign result. A real Windows netstat always lists sockets,
  # so zero rows is an error, not an empty machine.
  if ($rows | is-empty) {
    error make {
      msg: $"netstat returned no TCP/UDP rows: ($exe) exited 0 with no parseable sockets; refusing to report ports as free"
    }
  }
  $rows
}

# A TCP row is a listener when it has no peer; UDP has no connection at all.
def is-listener [row: record] {
  if $row.proto == 'UDP' { return true }
  $row.foreign in ['0.0.0.0:0' '[::]:0']
}

# Drop the trailing `:PORT`, leaving the bound address (IPv6 keeps its colon
# groups, so this must trim from the end and not replace the first match).
def strip-port [local: string, suffix: string] {
  let keep = (($local | str length) - ($suffix | str length))
  $local | str substring 0..<$keep
}

# Who is listening on a port: {port, listening, protocol, address, pid, process}.
# A free port returns listening: false and nulls for everything else.
#
# A `netstat` that fails, is missing, or returns no parseable socket rows raises
# instead of reporting the port free: "free" must mean "netstat looked and saw
# nothing", never "netstat did not work".
#
# # Example
# > aux-port-check 8080 | get process
export def aux-port-check [port: int] {
  if $port < 0 or $port > 65535 {
    error make { msg: $"port must be 0..65535, got ($port)" }
  }

  let suffix = $":($port)"
  let hits = (socket-rows
    | where { |r| $r.local | str ends-with $suffix }
    | where { |r| is-listener $r })

  if ($hits | is-empty) {
    return {
      port: $port
      listening: false
      protocol: null
      address: null
      pid: null
      process: null
    }
  }

  # Deterministic pick when several sockets share the port (IPv4 + IPv6, or a
  # UDP socket held by more than one process).
  let hit = ($hits | sort-by proto pid local | first)
  let owners = (ps | where pid == $hit.pid)
  let name = (if ($owners | is-empty) { null } else { $owners.0.name })

  {
    port: $port
    listening: true
    protocol: $hit.proto
    address: (strip-port $hit.local $suffix)
    pid: $hit.pid
    process: $name
  }
}

# Block until a port is listening, then return the same record as aux-port-check.
# Raises if it never opens within --timeout seconds. Polls every --interval ms.
#
# # Example
# > aux-wait-for-port 8080 --timeout 15
export def aux-wait-for-port [port: int, --timeout: int = 30, --interval: int = 250] {
  if $timeout < 0 {
    error make { msg: $"--timeout must be >= 0, got ($timeout)" }
  }
  if $interval < 1 {
    error make { msg: $"--interval must be >= 1, got ($interval)" }
  }

  # Note: `date now` is settable wall-clock time — Nushell exposes no monotonic
  # timer — so an NTP/WM_TIMECHANGE step during the wait can end it early or
  # extend it. The port range and the timeout/interval bounds are validated.
  let deadline = ((date now) + ($timeout * 1sec))
  mut last = (aux-port-check $port)

  while ((not $last.listening) and ((date now) < $deadline)) {
    sleep ($interval * 1ms)
    $last = (aux-port-check $port)
  }

  if not $last.listening {
    error make { msg: $"port ($port) was not listening within ($timeout)s" }
  }
  $last
}
