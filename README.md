# Gander

Gander is a small CLI library for the [Goose](https://github.com/aardappel/goose)
programming language. It builds a command tree from Goose enums and dispatches
matching `exec` overloads for the root command and selected subcommands.

> **Note:** Gander's API is unstable until v2.0.0. Breaking changes may land in
> any release before then.

## Features

- Define commands and nested subcommands with enum variants and fields.
- Parse flags, value options, and required positional arguments.
- Add short descriptions, long descriptions, and nested help output.
- Dispatch through typed `exec` overloads that receive name-keyed argument values.
- Declare required or defaulted text, integer, and boolean arguments.
- Convert custom argument types with a parser function and read every value
  through one generic `get<T>` accessor.

## Requirements

The only requirement is Goose v2026.4 (runtime dce889723a23) or later.

## Quick start

Create a Goose program that imports Gander, describes the command tree
with enums, and defines an overload for every value that should execute.
Command variants declare arguments by name in an `ArgumentSchema`:

```goose
import gander from "https://github.com/ShuklArnav/Gander@latest";

enum CLI {
    hello {
        const shortdesc: u8[:] = "Print a greeting",
        const desc:      u8[:] = "",
        const arguments: ArgumentSchema = arguments([
            positional<const u8[:]>("name", "world", ""),
            flag("loud"),
        ]),
    },
}

fn exec(args) {}
fn exec(_: CLI.hello, args: ArgumentValues) {
    print("Hello ", gander::get<const u8[:]>(args, "name"), "!");
    if gander::get<bool>(args, "loud") {
        print("Hello loudly!");
    }
}

fn main() {
    let cli .= gander::CLI<CLI>("my-tool", "An example Gander CLI");
    cli.run<CLI>();
}
```

`ArgumentSchema` is a fixed-size view over declaration-order argument
declarations. `ArgumentValues` is the dictionary passed to handlers.

`run<T>(command)` uses Gander's default parser, which reads the process
arguments; `run<T>(command, args)` accepts an explicit argument list. To
provide a parser, pass a compile-time function value to `run<T, F>`:

```goose
fn customParser(command: gander::Command&, args: u8[:][:]) -> bool {
    gander::parse(command, args)
}

cli.run<CLI>(customParser);
```

The parser signature is
`fn(Command&, u8[:][:]) -> bool`. It receives the command tree and a copy of
the argument list, and returns whether parsing succeeded. Custom parsers
can populate dispatch state with `recordCommand`, `recordOption`,
`recordFlag`, and `recordPositional`, or report failure with
`setParseError`. Gander validates required arguments and converts recorded
values before calling handlers. Use `requestHelp(command)` to display help
without dispatching callbacks.

After parsing and typed conversion succeed without a help request, Gander calls
the overload for each selected command in root-to-leaf order. The root
`fn exec(args)` overload runs first on every invocation, before parsing, so it
also runs when parsing fails or help is requested. Command callbacks receive
the variant's `ArgumentValues` dictionary:

```goose
fn exec(_: CLI.hello, args: ArgumentValues) {
    print(gander::get<const u8[:]>(args, "name"));
}
```

A selected group command is called even when no child command is selected.
Parse errors, conversion failures, and help requests display output and skip
the command callbacks.

## Command model

The top-level enum supplies the root command. Each variant becomes a
subcommand name.

```goose
enum CLI {
    serve {
        const shortdesc: u8[:] = "Start the server",
        const desc:      u8[:] = "Start the development server",
        const arguments: ArgumentSchema = arguments([]),
        const commands:  ServerCommands,
    },
}

enum ServerCommands {
    start {
        const shortdesc: u8[:] = "Start",
        const desc:      u8[:] = "",
        const arguments: ArgumentSchema = arguments([
            positional<const u8[:]>("config"),
            option<i64>("port", 8080, "Listen on this port"),
        ]),
    },
    stop {
        const shortdesc: u8[:] = "Stop",
        const desc:      u8[:] = "",
        const arguments: ArgumentSchema = arguments([]),
    },
}

fn exec(args) {}
fn exec(_: CLI.serve, _args: ArgumentValues) {}
fn exec(_: ServerCommands.start, args: ArgumentValues) {
    print("Serving ", gander::get<const u8[:]>(args, "config"), " on ",
        gander::get<i64>(args, "port"));
}
fn exec(_: ServerCommands.stop, _args: ArgumentValues) {}
```

- `shortdesc` and `desc` control command help text.
- `commands` names a nested enum type.
- `arguments` is an `ArgumentSchema` built from named argument declarations.
- Variant names become command names without additional conversion.

`ArgumentSchema` is a fixed-size view over a declaration-order argument list;
`arguments([ ... ])` validates duplicate names, copies the declarations into
pooled storage, and exposes `count` and `items`. `ArgumentValues` is the
handler's name-keyed dictionary. Positional declarations retain their order. Use
`positional<T>(name, desc?)` and `option<T>(name, desc?)` for required values,
and the `positional<T>(name, value, desc?)` and `option<T>(name, value, desc?)`
overloads for values with defaults. A text default uses the three-argument form
so it is not read as a description:
`positional<const u8[:]>("name", "world", "")`.
`flag(name, desc?)` declares a boolean flag that defaults to `false`.
Handlers read values with `get<T>(args, name)`: use `get<const u8[:]>`,
`get<bool>`, or `get<i64>` for the built-in types, and check explicit
presence with `isProvided(args, name)`. Accessors fail for unknown names, and
the typed accessors fail when the stored text cannot be converted.
Value options and positionals without defaults are required. Use
`arguments([])` for commands with no arguments.

### Custom argument types

Any other type can be used for a positional or value option. Convert the
recorded text with a global `fn parse(const u8[:]) -> T` and read it through
`get<T>`:

```goose
import std;

struct Endpoint {
    host: const u8[:],
    port: i64,
}

fn parse(text: const u8[:]) -> Endpoint {
    let parts = split(text, ':');
    let port, ok = parse_int(parts[1]);
    Endpoint { parts[0], port }
}

enum CLI {
    connect {
        const arguments: ArgumentSchema = arguments([
            positional<Endpoint>("endpoint", "HOST:PORT"),
        ]),
    },
}

fn exec(_: CLI.connect, args: ArgumentValues) {
    let endpoint = gander::get<Endpoint>(args, "endpoint");
    print(endpoint.host, ":", endpoint.port);
}
```

The parser can have any name when it is passed to the three-argument form:
`get<Endpoint>(args, "endpoint", parseEndpoint)`. This is the general form and
also works for parsers declared in a namespace. Custom defaults are stored
through their text form, so define a `format` overload for a custom type whose
default should parse back predictably.

A flag is written as `--name`; a value option accepts either `--name=value`
or a value in the next token. `--` ends option parsing, and `-h`/`--help`
print help. Positionals are ordered as declared in the `arguments` list.
The default parser rejects unknown options, invalid typed values, missing
required arguments, and extra positionals. A defaulted group positional can
be omitted before a child command; a matching child command name takes
precedence over remaining optional positionals. The root `fn exec(args)`
callback runs on every invocation, before parsing, so it also runs for help and
parse failures. After successful parsing without a help request, Gander calls
each selected command in root-to-leaf order; a selected group callback still
runs when no child is selected. `parseError` provides parse-error information.

## Running the example

```powershell
goose check test/test.goose
goose test/test.goose
goose test/test.goose --debug
goose check test/parse.goose
goose test/parse.goose
goose check test/custom.goose
goose test/custom.goose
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
gander.goose        Public package entry point
src/
    init.goose      Namespace bootstrap and public reexports
    model.goose     Core types, pools, and command links
    arguments.goose Argument declarations, schemas, and value accessors
    commands.goose  Command-tree construction from enum reflection
    parser.goose    Parse state, default parser, and validation
    help.goose      Help formatting
    run.goose       Argument resolution, dispatch, and run overloads
test/
    test.goose      Focused integration example
    parse.goose     Parser and validation integration example
    custom.goose    Custom argument type and conversion integration example
```

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Changes to command construction,
parsing, conversion, or dispatch should be typechecked and executed against all
examples.

## License

Gander is available under the [Apache License 2.0](LICENSE).

## Documentation

See the guides in [`docs/`](docs/README.md):

- [Building a CLI](docs/building-a-cli.md)
- [Argument parsing](docs/argument-parsing.md)
- [Custom parsers](docs/custom-parsers.md)
- [API reference](docs/api-reference.md)