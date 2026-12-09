# TEMPLATE — copy this file to `utilities/<group>.nu` when the group is backed
# by a `scripts/<group>.ps1`.
#
# Use this instead of `module.nu` when the Nushell command only wraps a
# PowerShell backend: `win32.nu` -> `scripts/win32.ps1`, `process.nu` ->
# `scripts/process.ps1`. Pure-Nushell groups (`port.nu` uses `netstat`,
# `log.nu` uses `open-text`) take `module.nu`; they spawn a System32 tool, not
# a script.
#
# The shape below is the whole contract between the two halves:
#
#   1. Resolve the script beside the module, never from the current directory.
#   2. Resolve PowerShell with `ps-exe`, which pins System32 so a planted
#      `powershell.exe` in the repo is never executed.
#   3. Run it with `complete`, check `exit_code`, and surface only the *first*
#      stderr line. PowerShell appends its whole call-site bracket to an error;
#      the first line is the only one that names the actual cause.
#   4. The script prints ASCII JSON (every non-ASCII character escaped as
#      `\uXXXX`), so the boundary is code-page agnostic: `| from json` and
#      nothing else. Non-ASCII input travels through the environment
#      (`--extra-env`), never through argv, which mangles it.
#
# After copying, follow templates/WALKTHROUGH.md in order:
#   module -> register in utilities/mod.nu -> INDEX row -> test -> run tests
#
# Group: Windows clipboard helpers (rename to the real group).

# `../utilities/` keeps this file parseable while it sits in templates/. Once
# copied to `utilities/<group>.nu`, simplify it to `use internal.nu [ps-exe]`;
# both spellings resolve to the same file.
use ../utilities/internal.nu [ps-exe]

# The script this module wraps. `path self` is the module file, so the lookup
# survives any working directory the caller happens to be in.
const clipboard_ps1 = (path self | path dirname | path join '..' 'scripts' 'clipboard.ps1')

# Run clipboard.ps1 and return its trimmed stdout.
#
# Only the first stderr line is used: the rest is PowerShell's call-site
# bracket, which buries the actual reason.
#
# `--extra-env` passes values through the environment rather than argv, because
# a non-ASCII command-line argument is mangled on the way through the native
# command line. The script reads them with `$env:NAME`.
#
# Private: no `export`, so it stays inside this module.
def run-clipboard [args: list<any>, --extra-env: record = {}] {
  let exe = (ps-exe)
  let result = (with-env $extra_env {
      ^$exe -NoProfile -ExecutionPolicy Bypass -File $clipboard_ps1 ...$args | complete
    })
  if $result.exit_code != 0 {
    let why = (($result.stderr | default '') | str trim | lines | first | default null)
    error make {
      msg: (if $why == null { $"clipboard helper exited ($result.exit_code)" } else { $why })
    }
  }
  $result.stdout | str trim
}

# Read the clipboard as a record.
#
# The script prints one ASCII-JSON object, so `from json` is the entire
# boundary: no `lines`, no `split column`, no re-encoding.
#
# # Example
# > aux-clipboard-get | get text
export def aux-clipboard-get [] {
  run-clipboard ['-Action' 'Get'] | from json
}

# Copy text to the clipboard.
#
# The value is non-ASCII far more often than not, so it travels through the
# environment (see run-clipboard) and the result comes back as a JSON record.
#
# # Example
# > aux-clipboard-set "héllo" | get chars
export def aux-clipboard-set [text: string] {
  run-clipboard ['-Action' 'Set'] --extra-env { AUX_TEXT: $text } | from json
}

# A state-changing action with the project's dry-run convention.
#
# `--dry-run` is forwarded to the script, which resolves the target and prints
# `{action, target, planned, sent: false}` without touching anything. A real
# send returns `sent: true`. Keep this shape: the caller can inspect a
# destructive command before it runs, and the test can assert on `planned`
# without side effects.
#
# `--yes` is the consent gate for anything that writes to the real desktop or
# clipboard; without it the script refuses and names the resolved target.
#
# # Example
# > aux-clipboard-paste --dry-run
# > aux-clipboard-paste --yes
export def aux-clipboard-paste [--yes, --dry-run] {
  let psargs = ['-Action' 'Paste']
  let psargs = (if $dry_run { $psargs | append '-DryRun' } else { $psargs })
  let psargs = (if $yes { $psargs | append '-Yes' } else { $psargs })
  run-clipboard $psargs | from json
}

# A command whose backend answers with a bare token ("OK", "EMPTY") instead of
# JSON. Return the string as-is; do not invent a record around it.
#
# # Example
# > aux-clipboard-clear
# OK
export def aux-clipboard-clear [] {
  run-clipboard ['-Action' 'Clear']
}
