# Smoke-test example utility.
# Replace this with real utilities once the harness has real consumers.

# Greet a person by name.
#
# # Example
# > aux-hello "world"
# Hello, world!
export def aux-hello [
  name: string = "world"  # who to greet
] {
  $"Hello, ($name)!"
}
