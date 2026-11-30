# Gander

Gander is a small CLI library for the [Goose](https://github.com/aardappel/goose)
programming language. It builds a command tree from Goose enums and dispatches
matching `exec` overloads for the root command and selected subcommands.
See [CONTRIBUTING.md](CONTRIBUTING.md) for more details.

## Features

- Define commands and nested subcommands with enum variants and fields.
- Parse flags, value options, and required positional arguments.
- Add short descriptions, long descriptions, and nested help output.
- Dispatch through typed `exec` overloads that receive name-keyed argument values.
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
Command variants declare arguments by name in an `ArgumentSchema`:

```goose
import gander from "..";

enum CLI {
    hello {
        shortdesc: const u8[:] = "Print a greeting",
        desc:      const u8[:] = "",
        arguments: gander::ArgumentSchema = gander::arguments([
            gander::positional_default<const u8[:]>("name", "world"),
            gander::flag("loud"),
        ]),
    },
}

fn exec(_: CLI) {}
fn exec(_: CLI.hello, args: gander::ArgumentValues) {
    print("Hello ", gander::get_text(args, "name"), "!");
    if gander::get_boolean(args, "loud") {
        print("Hello loudly!");
    }
}

fn main() {
    let cli .= gander::CLI<CLI>("my-tool", "An example Gander CLI");
    gander::run<CLI>(cli);
}
```

`ArgumentSchema` is a fixed-size view over name-keyed slots. `ArgumentValues`
is the dictionary passed to handlers.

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
variant's `ArgumentValues` dictionary:

```goose
fn exec(_: CLI.hello, args: gander::ArgumentValues) {
    print(gander::get_text(args, "name"));
}
```

A selected group command is called even when no child command is selected.
Parse errors, conversion failures, and help requests display output and skip
all callbacks.

## Breaking API change

Argument declarations now produce an `ArgumentSchema` view over name-keyed
slots; command handlers receive resolved values as a name-keyed
`ArgumentValues` dictionary. Replace per-command `*Args` structs and
`fn exec(_: CLI.variant, args: SomeArgs)` parameters with
`fn exec(_: CLI.variant, args: gander::ArgumentValues)`; root callbacks remain
`fn exec(_: CLI)`. Read values with `get_text`, `get_boolean`, and
`get_integer`, and check whether an argument was explicitly supplied with
`is_provided`. All accessors fail for unknown names; typed value accessors
also fail when the stored value has the wrong type. Define `arguments` for
every command variant, using an empty schema when it has no arguments.

Define an `exec` overload for the root enum and for every command variant
intended to run. Do not rely on omitted overloads being skipped or resolved in
a particular way.

## Command model

The top-level enum supplies the root command. Each variant becomes a
subcommand name.

```goose
enum CLI {
    serve {
        shortdesc: const u8[:] = "Start the server",
        desc:      const u8[:] = "Start the development server",
        arguments: gander::ArgumentSchema = gander::arguments([]),
        commands:  ServerCommands,
    },
}

enum ServerCommands {
    start {
        shortdesc: const u8[:] = "Start",
        desc:      const u8[:] = "",
        arguments: gander::ArgumentSchema = gander::arguments([
            gander::positional<const u8[:]>("config"),
            gander::option_default<i64>("port", 8080, "Listen on this port"),
        ]),
    },
    stop {
        shortdesc: const u8[:] = "Stop",
        desc:      const u8[:] = "",
        arguments: gander::ArgumentSchema = gander::arguments([]),
    },
}

fn exec(_: CLI) {}
fn exec(_: CLI.serve, _args: gander::ArgumentValues) {}
fn exec(_: ServerCommands.start, args: gander::ArgumentValues) {
    print("Serving ", gander::get_text(args, "config"), " on ",
        gander::get_integer(args, "port"));
}
fn exec(_: ServerCommands.stop, _args: gander::ArgumentValues) {}
```

- `shortdesc` and `desc` control command help text.
- `commands` names a nested enum type.
- `arguments` is an `ArgumentSchema` built from named argument declarations.
- Variant names become command names without additional conversion.

`ArgumentSchema` is a fixed-size view over the key/value slots of a name-keyed
dictionary; `arguments([ ... ])` builds the dictionary and freezes its slots
in pooled storage. It exposes `count` and `slots`, not dictionary mutators.
`ArgumentValues` is the handler's name-keyed dictionary. Positional
declarations retain their order. Use `positional<T>(name, desc?)` and
`option<T>(name, desc?)` for required values.
`positional_default<T>(name, default, desc?)` and
`option_default<T>(name, default, desc?)` declare values with defaults.
`flag(name, desc?)` declares a boolean flag that defaults to `false`.
Supported value types are `const u8[:]`, `bool` (`true` or `false`), and
`i64`. Handlers read values with `get_text(args, name)`,
`get_boolean(args, name)`, or `get_integer(args, name)` and check explicit
presence with `is_provided(args, name)`. All accessors fail for unknown
names; typed value accessors also fail when the stored value has the wrong
type. Value options and positionals without defaults are required. Use
`gander::arguments([])` for commands with no arguments.

A flag is written as `--name`; a value option accepts either `--name=value`
or a value in the next token. `--` ends option parsing, and `-h`/`--help`
print help. Positionals are ordered as declared in the `arguments` list.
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