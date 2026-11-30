# Task Manager sample

This runnable Goose program models a small project/task manager CLI named
`work`. Its callbacks print the selected action and parsed values; they do not
read or modify files, make network calls, or change persistent state.

## Multi-file command organization

```text
sample/
  main.goose              Root CLI enum, imports, and sample invocations
  commands/
    projects.goose        Project command enum and callbacks
    tasks.goose           Task command enum and callbacks
```

The root `CLI` enum in `main.goose` imports and composes `ProjectCommands` and
`TaskCommands` from separate modules. Those modules define their own command
variants and typed `exec` overloads, showing how a larger CLI can keep command
groups in different files and directories.

## Gander features shown

- Enum-based root and nested command construction with `gander::CLI<T>`.
- Root-to-leaf typed `exec` callback dispatch.
- Flag and value options, including both `--name value` and `--name=value`.
- Required positional arguments with names and help descriptions.
- Callback accessors: `has_option`, `flag`, `option_value`, `positional`, and
  `positional_count`.
- Explicit argument lists for repeatable invocations.
- Built-in help and parse-error output, without callback dispatch on either.

The sample runs `project create` and `task add`, then requests help and
intentionally omits the required project name to demonstrate a parse failure.
The successful commands print their parsed inputs rather than performing the
corresponding operation.

## Check and run

From the repository root:

```powershell
goose check sample\main.goose
goose sample\main.goose
```

Use `--debug` to enable overflow, range, and tag checks:

```powershell
goose sample\main.goose --debug
```