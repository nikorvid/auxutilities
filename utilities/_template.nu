# TEMPLATE — copy to `utilities/<name>.nu`, rename the command, then:
#   1. add `export use <name>.nu *` to utilities/mod.nu
#   2. add tests/<name>_test.nu
#   3. add a row to INDEX.md
#   4. run `nu tests/run-tests.nu`

# <one-line description of what the command does>
#
# # Parameters
# - `value`: <description>
#
# # Example
# > aux-example "input"
# <expected output>
export def aux-example [
  value: string  # <description>
] {
  $value
}
