# code-mode — the `execute` boundary, from the failures

`execute` takes a plain JavaScript program body and nothing else: no imports,
no `eval`, no `globalThis`, no timers. Every tool is a property of `tools`, so
a call is always `tools.<namespace>.<name>({ ... })` — the exact signature is
whatever `search(...)` returns, never what the tool "probably" takes.

These are the mistakes that actually cost calls, each with its real error text.

## `{ command: ... }` → `{ input: ... }`

The Nushell tool's single argument is `input` (the source to evaluate). Any
other key fails validation:

```js
// WRONG — eight of these in the transcripts
await tools.nushell.evaluate({ command: "ls | length" });
```

```text
Invalid arguments for tool "nushell_evaluate":
- input: Missing key

Arguments provided:
{
  "command": "ls"
}
```

```js
// RIGHT
const r = await tools.nushell.evaluate({ input: "ls | length" });
return r.output;
```

Note the tool id in the error is `nushell_evaluate` (underscores there,
dots in `tools.nushell.evaluate`). That is not a second tool.

## `Unknown tool 'nushell.run'`

`nushell.run` does not exist. The Nushell namespace has exactly three tools:
`evaluate`, `list_commands`, `command_help`.

```text
Error: Unknown tool 'nushell.run'. Did you mean tools.nushell.evaluate?
```

Do not guess a sibling name — look it up:

```js
const hits = await search({ query: "nushell" });
return hits.items.map(i => i.path);
// ["tools.nushell.evaluate", "tools.nushell.list_commands", "tools.nushell.command_help"]
```

`search` is the global, unnamespaced function; it returns `{path, description,
signature}` entries, and `path` is the literal call expression.

## `nu` as a variable name

`nu` is reserved by the Nushell side, so a variable called `nu` reads as the
command/builtin and fails. Pick a neutral name:

```js
// WRONG
const nu = String.raw`C:\Users\porky\.cargo\bin\nu.exe`;
await tools.nushell.evaluate({ input: `${nu} --version` });

// RIGHT
const exe = String.raw`C:\Users\porky\.cargo\bin\nu.exe`;
const nuExe = exe;
```

The same applies to `result`, `input` and `error` when they shadow a parameter
you are about to read — only `nu` has a builtin meaning, but the habit is cheap.

## `Code must be plain JavaScript written as a program body`

`execute` already wraps your source in an async program body. An outer wrapper
(markdown fence, `async () => { ... }`, an IIFE, a bare function definition)
is rejected before anything runs:

```text
Code must be plain JavaScript written as a program body
```

```js
// WRONG — a function, not a body
async () => {
  return await tools.nushell.evaluate({ input: "ls" });
}
```

```js
// RIGHT — statements, then an explicit return
const r = await tools.nushell.evaluate({ input: "ls | length" });
return r.output;
```

Top-level `await` and top-level `return` are both fine. What is not fine is
wrapping them in something the runtime then has to unwrap.

## Windows paths in template literals

A single backslash is an escape: `\n` becomes a newline, `\t` a tab, and `\w`
silently loses the slash. So `` `C:\workspace2\nushell` `` is
`C:workspace2<newline>ushell` — a path that looks fine in the prompt and does
not exist on disk.

```js
// WRONG — silent corruption
const p = `C:\workspace2\nushell`;

// RIGHT — String.raw keeps every backslash
const p = String.raw`C:\workspace2\nushell`;

// ALSO RIGHT — forward slashes work everywhere on Windows
const q = "C:/workspace2/nushell";
```

Use `String.raw` when the string is a real Windows path, and forward slashes
when interpolating into Nushell or JSON, where `\` needs escaping again.

## Truncated output → `$history.N`

An `evaluate` result over the inline limit comes back as a note, not the data:

```json
{"history_index": 33, "note": "output truncated, full result in $history.33"}
```

The full value is kept server-side; slice it in the next call with that exact
index (indices never shift):

```js
await tools.nushell.evaluate({ input: "$history.33 | lines | length" });
// 5000
```

Do not re-run the command to "get it again" — the answer is already saved.

## Long calls → `$env.NU_MCP_PROMOTE_AFTER`

Calls that run past the promote-after threshold become background jobs, and the
call errors with a job id instead of a result. Raise the threshold before the
long call (the variable persists across `evaluate` calls):

```js
await tools.nushell.evaluate({ input: "$env.NU_MCP_PROMOTE_AFTER = 10min" });
await tools.nushell.evaluate({ input: "cargo build --workspace" });   // stays synchronous

// If it was promoted anyway:
await tools.nushell.evaluate({ input: "job list" });
await tools.nushell.evaluate({ input: "job recv" });   // full, untruncated output
```

## `Promise.all` for independent calls

Batch independent calls in one program instead of paying a round-trip each:

```js
const [a, b, c] = await Promise.all([
  tools.nushell.evaluate({ input: "open package.json | get version" }),
  tools.nushell.evaluate({ input: "aux-git-branch" }),
  tools.opencode.worktree_list(),
]);
return { version: a.output, branch: b.output, worktrees: c.worktrees.length };
```

One caveat: the Nushell server evaluates one call at a time, so two
`evaluate` calls queue behind each other — `Promise.all` there saves context
and round-trips, not wall-clock. Real concurrency comes from mixing servers
(Nushell + browser + opencode).

## PowerShell eats `$` before Nushell sees it

`nu -c "..."` in PowerShell expands `$env:FOO`, `$history`, `$in` and every
other `$` in the *outer* shell first, so Nushell receives a mangled fragment
and fails with something like `Continue='Stop'; = & nu`. The same happens when
a command string is assembled by hand.

```powershell
# WRONG — double quotes: PowerShell expands $env:Path, $? ...
nu -c "print $env:Path"
```

Use single quotes (PowerShell does not expand them) or, for anything longer
than a line, a script file:

```powershell
# RIGHT — literal
nu -c 'print $env:Path'
nu -c 'ls **/*.nu | length'

# RIGHT — no shell quoting at all
nu C:\workspace2\auxutilities\tools\myscript.nu
```

When the harness gives you a `shell` tool, pass the command as one string with
single quotes around the Nushell program and set `workdir` rather than `cd`.
