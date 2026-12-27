# Task Manager sample

This runnable Goose program models a small project/task manager CLI named
`work`. Its callbacks print the selected action and parsed values; they do not
read or modify files, make network calls, or change persistent state.

## Multi-file command organization

```text
sample/
  main.goose              Root file: package imports and sample invocations
  src/
    init.goose            Root CLI enum and root exec callback
    commands/
      projects.goose      Project command enum and callbacks
      tasks.goose         Task command enum and callbacks
```

The root `CLI` enum in `src/init.goose` imports and composes `ProjectCommands`
and `TaskCommands` from separate modules. Those modules define their own command
variants and typed `exec` overloads, showing how a larger CLI can keep command
groups in different files and directories.

## Gander features shown

- Enum-based root and nested command construction with `gander::CLI<T>`.
- The default `parsing::parsers` registry imported from `gander.defaults`.
- A root `fn exec(ctx: ExecContext&)` callback that always runs, plus typed
  command callbacks.
- A root `flag` read through the parent context chain.
- Flag and value options, including both `--name value` and `--name=value`.
- Command and argument aliases, including short flags such as `-o` and `-a`.
- Required positional arguments with names and help descriptions.
- Trailing sentinel capture stored as a marker payload and decoded with
  `sentinelTokens`.
- Callback accessors: generic `getArg<T>`, `getSource`, and `findRoot`.
- Explicit argument lists for repeatable invocations.
- Explicit `defaultHandleErrors` and `defaultHandleHelp` calls; command
  callbacks are skipped when a handler stops dispatch, but the root callback
  always runs.

The sample runs `project create` and `task add` (the latter with trailing
`--@` tokens), then requests help and intentionally omits the required project
name to demonstrate a parse failure. The successful commands print their parsed
inputs rather than performing the corresponding operation.

## Check and run

From the repository root:

```powershell
python scripts/runTests.py
```

To run just the sample:

```powershell
goose check sample\main.goose
goose sample\main.goose
```