# Gander

[![Goose Package Index](https://safdafang.github.io/goose-index/badges/shuklarnav-gander.svg)](https://safdafang.github.io/goose-index/p/shuklarnav-gander/)

Gander is a small CLI library for the [Goose](https://github.com/aardappel/goose)
programming language. It builds a command tree from Goose enums and dispatches
matching `exec` overloads for the root command and selected subcommands.

## Philosophy

Gander is an extremely thin wrapper with out-of-the-box-like defaults.

- The defaults should make a normal CLI pleasant to build, but they must not be
  a cage. Commands, argument declarations, parsing, validation, help, and
  dispatch are ordinary Goose types and functions that users can reuse, wrap,
  replace, or compose.
- Parsing and validation are separate concerns. The parser core walks the
  argument tokens once, keeps the current command schema active, and asks the
  declared parser for each argument to claim tokens. Validation checks required
  arguments and built-in value text with `validation::validate`, and conversion
  turns recorded text into the declared type with `validation::parse`.
- There is no internal/external API split. If Gander can do something, a user
  can do it too. Gander is meant to be a foundation for other Goose libraries
  as well as for complete CLIs; a library can add Windows-style parsing, for
  example, and users can combine it with Gander's defaults.
- Defaults are conventions, not constraints. The built-in Unix/GNU-style
  parsers, argument helpers, validation, and help output are starting points
  that users can compose with their own implementations.

> [!WARNING]
> Gander's API is unstable until v2.0.0. Breaking changes may land in
> any release before then.

## Features

- Define commands and nested subcommands with enum variants and fields.
- Give commands and named arguments aliases; the first name is canonical.
- Parse flags, value options, required positionals, and trailing sentinel
  arguments.
- Add short descriptions, long descriptions, and nested help output.
- Dispatch through typed `exec` overloads that receive an `ExecContext&`.
- Read command values with `getArg<T>` and their origin with `getSource`; reach
  root values through the parent context chain.
- Run nested commands synchronously with the same `run<T>` entry point, with
  isolated context, arguments, and stop state per invocation.
- Declare required or defaulted text, integer, and boolean arguments.
- Convert custom argument types with a `validation::parse` overload or an
  explicit conversion function.
- Compose custom parser registries, argument declarations, and validation with
  the defaults.

## Requirements

The only requirement is Goose v2026.5 or later.

## Quick start

Create a Goose program that imports Gander and its default argument set, and
describes the command tree with enums:

```goose
import gander from "https://github.com/ShuklArnav/Gander@latest";
import gander.defaults;

enum CLI {
    hello {
        const shortdesc: u8[:] = "Print a greeting",
        const desc:      u8[:] = "",
        const arguments: Argument[:] = arguments([
            positional<const u8[:]>("name", "world", ""),
            flag("loud"),
        ]),
    },
}

fn exec(ctx: ExecContext&) {
    gander::defaultHandleErrors(ctx);
    gander::defaultHandleHelp(ctx);
    print("Starting");
}

fn exec(_: CLI.hello, ctx: ExecContext&) {
    print("Hello ", ctx.getArg<const u8[:]>("name"), "!");
    if ctx.getArg<bool>("loud") {
        print("Hello loudly!");
    }
}

fn main() {
    let cli .= gander::CLI<CLI>("my-tool", "An example Gander CLI");
    cli.run<CLI>();
}
```

`arguments([ ... ])` returns a declaration-order `Argument[:]`. Declaration
order also sets positional order.

## Parser registry

The registry is compile-time and owned by the program. Each variant names a
syntax that an argument can use. `import gander.defaults;` supplies the default
`parsing::parsers` enum with `flag`, `option`, `positional`, and `sentinel`,
together with their implementations and value conversions. The `sentinel`
variant carries its marker in its payload.

An extension library adds a variant and a matching `parsing::parser` overload.
A custom parser set imports the argument files it needs and defines its own
`parsing::parsers` enum instead of importing `gander.defaults`:

```goose
import gander.parsers.flag;
import gander.parsers.option;
import gander.parsers.positional;
import gander.parsers.sentinel;
import gander.validators;

enum parsing::parsers {
    flag,
    option,
    positional,
    sentinel { marker: const u8[:] },
    windowsFlag,
}

fn windowsFlag(name: const u8[:], desc: const u8[:] = "") -> Argument {
    return gander::makeDefaultArgument<bool>(
        [name],
        parsing::parsers.windowsFlag,
        false,
        desc,
    );
}

fn parsing::parser(
    _:        parsing::parsers.windowsFlag,
    argument: gander::Argument,
    ctx:      gander::ParserContext&,
) -> gander::ParserResult {
    let current = ctx.token();
    if current.len < 2 || current[0] != '/' {
        return gander::ParserResult.noMatch;
    }
    if current[1..] != argument.names[0] {
        return gander::ParserResult.noMatch;
    }

    ctx.record(argument.names[0], "true");
    ctx.advance();
    gander::ParserResult.matched
}
```

Dispatch is compile-time and flat: the core expands the user's
`parsing::parsers` enum and calls the matching `parsing::parser` overload. A
parser never calls another parser as a fallback. `Argument.names` holds the
canonical name first followed by any aliases; match every entry to accept
aliases, and record values under the canonical `argument.names[0]`. See
[Custom parsers](docs/custom-parsers.md).

## Parsing and validation

Gander treats parsing and conversion as separate stages:

- **Parsing** is the single-pass token loop. It walks `argv` once and keeps the
  active command schema. For each token it tries the command's named parsers,
  then child selection, then positionals, then reports an error.
- **Validation** checks required arguments after parsing, applies defaults, and
  checks built-in value text with `validation::validate`. `validation::parse`
  converts recorded text into the declared type and returns a trailing `bool`
  that reports whether the text was valid; it is not the parser stage.

Root arguments are declared on the root command through
`CLI<T>(name, desc, rootArguments)`. They are parsed only while the root schema
is active, before a subcommand is selected. Child callbacks reach them through
`ctx.parent` or `ctx.findRoot()`.

`run<T>(command)` uses the process arguments; `run<T>(command, args)` accepts
an explicit argument list. `parse(command, args)` runs the same parser and
validation without dispatching callbacks, and `parseError()` returns the last
standalone parse error.

## Execution lifecycle

After parsing and validation, Gander calls the root `fn exec(ctx: ExecContext&)`
overload on every invocation, including parse failures and help requests. The
root context contains the root values, the selected command, a singular
`error`, and help state.

The root callback decides how to react. Gander never prints a parse error, stops
dispatch, or exits on its own:

```goose
fn exec(ctx: ExecContext&) {
    gander::defaultHandleErrors(ctx);  // print the error and stop on failure
    gander::defaultHandleHelp(ctx);    // print help and stop on a help request
    print("Starting");
}
```

`defaultHandleErrors` and `defaultHandleHelp` are ordinary helpers. A custom
handler can inspect `ctx.error` or `ctx.helpRequested` and call `gander::stop()`
itself. `stop()` does not abort the callback that calls it; use
`gander::shouldStop()` when later code in the same root callback should be
skipped. Call `gander::exit(code)` when a callback should end the process.

A callback can run another command synchronously by calling
`gander::run<T>(root, args)` with the root command read from `ctx.root` and an
explicit argument list. A nested invocation has its own context, arguments, and
stop state; the caller's `ctx` and stop flag are restored when it returns.
Callbacks that contain nested runs must follow Goose's recursion rules:
declare them `recursive fn` with explicit signatures, and keep no growable,
variable-size, or other non-fixed locals or temporaries live across the nested
call. See [Nested invocations](docs/building-a-cli.md#nested-invocations).

If dispatch is not stopped, Gander calls the selected command callbacks in
root-to-leaf order. A selected group command is called even when no child
command is selected.

## Command model

The top-level enum supplies the subcommands of the root command. Each variant
becomes a command name.

```goose
enum CLI {
    serve {
        const shortdesc: u8[:] = "Start the server",
        const desc:      u8[:] = "Start the development server",
        const aliases:   const u8[:][..4] = ["s", "srv"],
        const arguments: Argument[:] = arguments([]),
        const commands:  ServerCommands,
    },
}

enum ServerCommands {
    start {
        const shortdesc: u8[:] = "Start",
        const desc:      u8[:] = "",
        const arguments: Argument[:] = arguments([
            positional<const u8[:]>("config"),
            option<i64>("port", 8080, "Listen on this port"),
        ]),
    },
    stop {
        const shortdesc: u8[:] = "Stop",
        const desc:      u8[:] = "",
        const arguments: Argument[:] = arguments([]),
    },
}

fn exec(ctx: ExecContext&) {
    gander::defaultHandleErrors(ctx);
    gander::defaultHandleHelp(ctx);
}

fn exec(_: CLI.serve, _ctx: ExecContext&) {}
fn exec(_: ServerCommands.start, ctx: ExecContext&) {
    print("Serving ", ctx.getArg<const u8[:]>("config"), " on ",
        ctx.getArg<i64>("port"));
}
fn exec(_: ServerCommands.stop, _ctx: ExecContext&) {}
```

- `shortdesc` and `desc` control command help text.
- `aliases` lists extra command names. The variant name is canonical and always
  first; use a fixed-capacity slice such as `const u8[:][..4]` for the enum
  field.
- `commands` names a nested enum type.
- `arguments` is an `Argument[:]` list built from argument declarations.
- Variant names become canonical command names without additional conversion.
  Sibling commands and aliases must be unique and command names cannot start
  with `-`.

`arguments([ ... ])` validates duplicate names across all names and copies
declarations into pooled storage. Use `positional<T>(name, desc?)` and
`option<T>(name, desc?)` for required values, and the
`positional<T>(name, value, desc?)` and `option<T>(name, value, desc?)`
overloads for defaults. A text default uses the three-argument form so it is
not read as a description: `positional<const u8[:]>("name", "world", "")`.
`flag(name, desc?)` declares a boolean flag that defaults to `false`.

`flag` and `option` also accept a name list (`const u8[:][:]` or an array
literal) such as `flag(["all", "a"], "Include everything")` or
`option<i64>(["port", "p"], 8080, "Listening port")`. The first name is
canonical and the remaining names are aliases. One-character names use the
short form `-x`; longer names use `--name`, so `["all", "a"]` accepts `--all`
and `-a`. Names are bare identifiers without leading `-`, `h` and `help` are
reserved for help, and duplicate names on one command are rejected.
`positional` and `sentinel` keep one name. `sentinel(name, marker, desc?)`
captures its marker and every token after it; decode a sentinel value with
`let tokens, valid = sentinelTokens(ctx.getArg<const u8[:]>("args"));`.

Read command values with `ctx.getArg<T>(name)` and their origin with
`ctx.getSource(name)`, which returns `gander::ArgumentSource.commandline`,
`gander::ArgumentSource.default`, or `gander::ArgumentSource.unset`. Read by
the canonical name: parsing one of an argument's aliases records the value
under its canonical name, while looking up an alias reports unknown/unset.
Each callback reads its own command's values; descendant callbacks reach root
and ancestor values through `ctx.parent` or `ctx.findRoot()`. `getArg` returns
`T, bool`; the trailing `bool` is false when the name is unknown or unset, or
when the recorded text cannot be converted to `T`. In a single-value context
the first result is returned, so `let port = ctx.getArg<i64>("port")` still
works. Unknown names do not abort. Value options and positionals without
defaults are required. Use `arguments([])` for commands with no arguments.

### Custom argument types

Any other type can be used for a positional or value option. Declare a
`validation::parse` overload to convert the recorded text, then read the value
through `getArg<T>`:

```goose
import std;

struct Endpoint {
    host: const u8[:],
    port: i64,
}

fn validation::parse(text: const u8[:], _: Endpoint) -> Endpoint, bool {
    let parts = split(text, ':');
    if parts.len != 2 { return Endpoint { text, 0 }, false; }
    let port, ok = parse_int(parts[1]);
    if !ok { return Endpoint { text, 0 }, false; }
    return Endpoint { parts[0], port }, true;
}

enum CLI {
    connect {
        const arguments: Argument[:] = arguments([
            positional<Endpoint>("endpoint", "HOST:PORT"),
        ]),
    },
}

fn exec(_: CLI.connect, ctx: ExecContext&) {
    let endpoint = ctx.getArg<Endpoint>("endpoint");
    print(endpoint.host, ":", endpoint.port);
}
```

The trailing `bool` from `validation::parse` reports validity; `getArg` forwards
it, so custom types report conversion failures non-abortingly.
A custom `validation::validate(text, _: T) -> bool` overload mirrors
`validation::parse` for explicit validity checks, while built-in text is checked
before callbacks by the core. A conversion function can have any name when it is
passed to the two-argument form:
`ctx.getArg<Endpoint>("endpoint", parseEndpoint)`; its signature is also
`fn(const u8[:], T) -> T, bool`. Custom defaults are stored through their text
form, so define `fn validation::repr(value: T) -> u8[>..]` for a custom type
whose default should parse back predictably.

A flag is written as `--name` (or `-x` for a one-character name); a value option
accepts either `--name=value` or a value in the next token, including the same
forms for aliases. `--` ends named parsing, and `-h`/`--help` request help.
Positionals are ordered as declared in the `arguments` list. The default parser
rejects unknown options, invalid typed values, missing required arguments, and
extra positionals. A defaulted positional can be omitted before a child
command; a matching child command name or alias takes precedence over remaining
optional positionals. Help lists canonical names first followed by aliases.

## Running the example

```powershell
python scripts/runTests.py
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

With `--help` or `-h` in the argument list passed to `run`, the root callback
receives a help request. Calling `defaultHandleHelp` prints the current command
tree and stops command callbacks.

## Project layout

```text
gander.goose        Public package entry point
defaults.goose      Default parsing::parsers enum, parser imports, and conversions
validators.goose    Default conversions for built-in value types
parsers/
    flag.goose       Boolean flag declaration and parser
    option.goose     Value option declaration and parser
    positional.goose Positional declaration and parser
    sentinel.goose   Trailing capture declaration and parser
src/
    init.goose      Namespace bootstrap and public reexports
    model.goose     Core types, pools, and command links
    arguments.goose Argument declarations and text conversion
    context.goose   Parser/exec contexts, value access, and lifecycle
    commands.goose  Command-tree construction from enum reflection
    parser.goose    Parser dispatch, single-pass token loop, and validation
    help.goose      Help formatting
    run.goose       Argument resolution, dispatch, and run overloads
test/
    test.goose       Command construction and dispatch example
    parse.goose      Parser, root option, and validation example
    global.goose     Root positional and option example
    custom.goose     Custom argument type and conversion example
    registry.goose   Custom parser variant example
    lifecycle.goose  Stop, error, and help lifecycle example
    nested.goose     Synchronous nested invocation example
    sentinel.goose   Trailing capture example
    aliases.goose    Command and argument alias example
```

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Changes to command construction,
parsing, conversion, or dispatch should be checked by running
`python scripts/runTests.py`.

## License

Gander is available under the [Apache License 2.0](LICENSE).

## Documentation

See the guides in [`docs/`](docs/README.md):

- [Building a CLI](docs/building-a-cli.md)
- [Argument parsing](docs/argument-parsing.md)
- [Custom parsers](docs/custom-parsers.md)
- [API reference](docs/api-reference.md)
- [Migrating from v1](docs/migration.md)
