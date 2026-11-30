# Gander

Gander is a small CLI library for the [Goose](https://github.com/aardappel/goose)
programming language. It builds a command tree from Goose enums and dispatches
matching `exec` overloads for the root command and selected subcommands.
See [CONTRIBUTING.md](CONTRIBUTING.md) for more details.

## Features

- Define commands and nested subcommands with enum variants and fields.
- Parse flags, value options, and required positional arguments.
- Add short descriptions, long descriptions, and nested help output.
- Dispatch through typed `exec` overloads that receive a variant arguments struct.
- Declare required or defaulted text, integer, and boolean arguments.

## Requirements

Gander uses compile-time reflection features from a separate Goose compiler
build rather than the mainstream compiler branch. In particular, this build
supports two or three bindings for `fields<T>`:

```goose
const for <NAME, ACCESSOR> in fields<MyStruct> {}
const for <NAME, ACCESSOR, TYPE> in fields<MyStruct> {}
```

The third binding is the field's expression type (read-type in this release).
It also works for enum variant fields.

## Quick start

Create a Goose program that imports Gander, describes the command tree
with enums, and defines an overload for every value that should execute.
Command variants carry typed arguments in an `arguments` struct field:

```goose
import gander from "..";

struct HelloArgs {
    name: gander::Argument<const u8[:]> =
        gander::positional_default<const u8[:]>("name", "world"),
    loud: gander::Argument<bool> = gander::flag("loud"),
}

enum CLI {
    hello {
        shortdesc: const u8[:] = "Print a greeting",
        desc:      const u8[:] = "",
        arguments: HelloArgs = HelloArgs { .. },
    },
}

fn exec(_: CLI) {}
fn exec(_: CLI.hello, args: HelloArgs) {
    print("Hello ", args.name.value, "!");
}

fn main() {
    let cli .= gander::CLI<CLI>("my-tool", "An example Gander CLI");
    gander::run<CLI>(cli);
}
```

`run<T>(command)` uses Gander's default parser, which reads the process
arguments; `run<T>(command, args)` accepts an explicit argument list. To
provide a parser, pass a compile-time function value to `run<T, F>`:

```goose
fn custom_parser(command: gander::Command&, args: u8[:][:]) -> bool {
    gander::parse(command, args)
}

gander::run<CLI>(cli, custom_parser);
```

The parser signature is
`fn(Command&, u8[:][:]) -> bool`. It receives the command tree and a copy of
the argument list, and returns whether parsing succeeded. Custom parsers
can populate dispatch state with `record_command`, `record_option`,
`record_flag`, and `record_positional`, or report failure with
`set_parse_error`. Gander validates required arguments and converts recorded
values before calling handlers. Use `request_help(command)` to display help
without dispatching callbacks.

After parsing and typed conversion succeed without a help request, Gander calls
the root `fn exec(_: CLI)` overload exactly once, then calls the overload for
each selected command in root-to-leaf order. Command callbacks receive the
variant's arguments struct:

```goose
fn exec(_: CLI.hello, args: HelloArgs) {
    print(args.name.value);
}
```

A selected group command is called even when no child command is selected.
Parse errors, conversion failures, and help requests display output and skip
all callbacks.

## Breaking API change

The command-handler API is now typed. Replace old `fn exec(_: CLI.variant)`
callbacks and global accessors with
`fn exec(_: CLI.variant, args: SomeArgs)`; root callbacks remain
`fn exec(_: CLI)`. The old zero-argument command-handler and accessor API
(`has_option`, `flag`, `option_value`, `positional`, and `positional_count`) is
removed. Define `arguments` for every command variant, using
`gander::EmptyArguments` for variants with no arguments.

Define an `exec` overload for the root enum and for every command variant
intended to run. Do not rely on omitted overloads being skipped or resolved in
a particular way.

## Command model

The top-level enum supplies the root command. Each variant becomes a
subcommand name.

```goose
struct StartArgs {
    config: gander::Argument<const u8[:]> =
        gander::positional<const u8[:]>("config"),
    port: gander::Argument<i64> =
        gander::option_default<i64>("port", 8080, "Listen on this port"),
}

enum CLI {
    serve {
        shortdesc: const u8[:] = "Start the server",
        desc:      const u8[:] = "Start the development server",
        commands:  ServerCommands,
        arguments: gander::EmptyArguments = gander::EmptyArguments {},
    },
}

enum ServerCommands {
    start {
        shortdesc: const u8[:] = "Start",
        desc:      const u8[:] = "",
        arguments: StartArgs = StartArgs { .. },
    },
    stop {
        shortdesc: const u8[:] = "Stop",
        desc:      const u8[:] = "",
        arguments: gander::EmptyArguments = gander::EmptyArguments {},
    },
}

fn exec(_: CLI) {}
fn exec(_: CLI.serve, _args: gander::EmptyArguments) {}
fn exec(_: ServerCommands.start, args: StartArgs) {
    print("Serving ", args.config.value, " on ", args.port.value);
}
fn exec(_: ServerCommands.stop, _args: gander::EmptyArguments) {}
```

- `shortdesc` and `desc` control command help text.
- `commands` names a nested enum type.
- `arguments` names a struct whose fields declare that command's arguments.
- Variant names become command names without additional conversion.

Use `positional<T>(name, desc?)` and `option<T>(name, desc?)` for required
values. Use `positional_default<T>(name, default, desc?)` and
`option_default<T>(name, default, desc?)` for values with defaults. Use
`flag(name, desc?)` for an optional boolean flag, which defaults to `false`.
Supported value types are `const u8[:]`, `bool` (`true` or `false`), and
`i64`. Each field is a `gander::Argument<T>`; handlers read its typed value
through `args.field.value` and inspect explicit presence with
`args.field.provided`. Value options and positionals without defaults are
required. Use `gander::EmptyArguments {}` for commands with no arguments.

A flag is written as `--name`; a value option accepts either `--name=value`
or a value in the next token. `--` ends option parsing, and `-h`/`--help`
print help. Positionals are ordered by their fields in the arguments struct.
The default parser rejects unknown options, invalid typed values, missing
required arguments, and extra positionals. A defaulted group positional can
be omitted before a child command; a matching child command name takes
precedence over remaining optional positionals. Help requests and parse
failures skip all callbacks. After successful parsing without a help request,
the root callback runs once, followed by callbacks for selected commands in
root-to-leaf order; a selected group callback still runs when no child is
selected. `parse_error` provides parse-error information.

## Running the example

```powershell
goose check test/test.goose
goose test/test.goose
goose test/test.goose --debug
goose check test/parse.goose
goose test/parse.goose
```

The example runs a fixed argument sequence and prints each selected `exec`
overload. It also demonstrates a nested command:

```text
Running `goose`
Running `goose command1` with --some=42 scope=default
Running `goose command1 subcommand2`
Running `goose`
Running `goose command1` with --some=7 scope=team-a
Running `goose command1 subcommand1` with input.txt
```

With `--help` or `-h` passed in a supported position, Gander prints the
current command tree:

```powershell
goose test/test.goose
```

## Project layout

```text
gander.goose       Public package entry point
src/init.goose     Namespace bootstrap and public reexports
src/cli.goose      Command construction and dispatch implementation
src/parse.goose    Argument parsing, validation, and dispatch
test/test.goose    Focused integration example
test/parse.goose   Parser and validation integration example
```

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Changes to `src/cli.goose` should be
typechecked and executed against `test/test.goose`.

## License

Gander is available under the [Apache License 2.0](LICENSE).

## Documentation

See the guides in [`docs/`](docs/README.md):

- [Building a CLI](docs/building-a-cli.md)
- [Argument parsing](docs/argument-parsing.md)
- [Custom parsers](docs/custom-parsers.md)
- [API reference](docs/api-reference.md)