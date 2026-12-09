# Minimal assertion helpers — this Nushell build has no built-in `assert`.

# Fail unless actual equals expected.
export def assert-equal [
  actual: any
  expected: any
  label: string = "assert-equal"
] {
  if $actual != $expected {
    error make {
      msg: $"($label): expected <($expected | to nuon)>, got <($actual | to nuon)>"
    }
  }
}

# Fail unless the condition is true.
export def assert-true [
  condition: bool
  label: string = "assert-true"
] {
  if not $condition {
    error make { msg: $"($label): expected true" }
  }
}

# Fail unless the closure raises. Pass --match to require a regex in the
# message, so a test asserts *why* something failed, not merely that it did.
#
# # Example
# > assert-raises { aux-grep '(' . } --match 'invalid regex'
export def assert-raises [
  closure: closure
  --match: string
  label: string = "assert-raises"
] {
  let outcome = (try {
      do $closure | ignore
      {raised: false, msg: ""}
    } catch { |err|
      let text = (try { $err.msg } catch { (try { $err | to nuon } catch { "" }) })
      {raised: true, msg: ($text | default "")}
    })

  if not $outcome.raised {
    error make { msg: $"($label): expected a raise, but it returned normally" }
  }
  if $match != null and not ($outcome.msg =~ $match) {
    error make {
      msg: $"($label): message <($outcome.msg)> does not match <($match)>"
    }
  }
}

# Fail unless Nushell refuses to *parse* the given source.
#
# try/catch cannot see parse errors (an unknown flag aborts the file before any
# assertion runs), so these need a child process.
export def assert-parse-fails [code: string, label: string = "assert-parse-fails"] {
  let exe = ($nu.current-exe)
  let result = (^$exe -c $code | complete)
  if $result.exit_code == 0 {
    error make { msg: $"($label): expected a parse failure for <($code)>" }
  }
}
