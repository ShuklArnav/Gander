# Argument parsing

Gander treats parsing and validation as separate concerns. Parsing recognizes
token syntax and produces an ordered parse result. Validation resolves that
result against the command tree, checks argument declarations and required
values, and converts recorded text to the declared types. `validation::parse`
is the conversion hook used during validation, not the parser stage.

> [!NOTE]
> The parser API is being redesigned around this boundary. The current default
> parser still performs command-aware parsing and validation together. See
> [REPOSITORY_DIRECTION.md](../REPOSITORY_DIRECTION.md) for the plan.

Gander's default parser reads `args()` and parses the first token after the
executable name as a root command.

```goose
cli.run<CLI>();
```

Pass an argument list explicitly for testing or embedding:

```goose
cli.run<CLI>([
    "my-tool",
    "serve",
    "--verbose",
    "public",
]);
```

`arguments([ ... ])` returns a declaration-order `Argument[:]` list. Resolved
handler values are a name-keyed dictionary.

## Declaring arguments

Declare each command's arguments in its `arguments` field. `arguments` checks
the declarations, copies them into pooled storage, and returns a
declaration-order `Argument[:]`:

```goose
enum CLI {
    serve {
        const arguments: Argument[:] = arguments([
            positional<const u8[:]>("input"),
            option<i64>("port", "Listening port"),
            flag("verbose"),
        ]),
    },
}

fn exec(_: CLI.serve, args: ArgumentValues) {
    print(args.getArg<const u8[:]>("input"), " ",
        args.getArg<i64>("port"), " ",
        args.getArg<bool>("verbose"));
}
```

Use `positional<T>(name, desc?)` for a required positional and the
`positional<T>(name, value, desc?)` overload for a positional with a default.
Use `option<T>(name, desc?)` for a required value option and the
`option<T>(name, value, desc?)` overload for a value option with a default.
`flag(name, desc?)` declares a boolean flag that defaults to `false`. A text
default uses the three-argument form so it is not read as a description.

The built-in value types are `const u8[:]`, `bool`, and `i64`. Boolean
options accept `true` or `false`. Handlers receive the command's resolved
values as an `ArgumentValues` dictionary. Read converted values by name with
`getArg<T>(values, name)`: `getArg<const u8[:]>`, `getArg<bool>`, and
`getArg<i64>` cover the built-in types, while any other `T` is a custom type
converted from the recorded text. `isProvided(values, name)` indicates explicit
presence, including when a value has a default. All accessors fail for an
unknown name, and the typed accessors fail when the stored text cannot be
converted. If a value option or positional has no default, it is required.
Commands with no arguments use `gander::arguments([])`.

## Custom argument types

Declare a custom positional or option with the same helpers and read it with
`getArg<T>`. A `validation::parse` overload is used by the two-argument form:

```goose
import std;

struct Endpoint { host: const u8[:], port: i64 }

fn validation::parse(text: const u8[:], _: Endpoint) -> Endpoint {
    let parts = split(text, ':');
    let port, ok = parse_int(parts[1]);
    assert(ok);
    Endpoint { parts[0], port }
}

enum CLI {
    connect {
        const arguments: Argument[:] = arguments([
            positional<Endpoint>("endpoint", "HOST:PORT"),
        ]),
    },
}

fn exec(_: CLI.connect, args: ArgumentValues) {
    let endpoint = args.getArg<Endpoint>("endpoint");
    print(endpoint.host, ":", endpoint.port);
}
```

The second parser parameter distinguishes overloads by type; Gander passes
`default<T>()` for it. Use the three-argument form for any other parser name:
`getArg<Endpoint>(args, "endpoint", parseEndpoint)`. Custom values are recorded
as text and converted when the handler reads them. A custom default is stored
through its text form with `repr`, so define
`fn validation::repr(value: T) -> u8[>..]` for a type whose default should
parse back predictably.

## Parsing forms

- `--verbose` sets a flag.
- `--port 8080` sets an option from the next token.
- `--port=8080` sets an option from the same token.
- `--` ends option parsing; remaining tokens are handled as positionals.
- `-h` or `--help` displays help for the current command.

Positionals are supplied in the order they appear in the `arguments` list.
A defaulted group positional can be omitted before a child command; a matching
child command name takes precedence over remaining optional positionals.

Unknown options, flags with values, missing required values, invalid typed
values, and extra positionals are errors. A parse or conversion failure prints
an error and command help and suppresses the command callbacks. A help request
also skips command callbacks. The root `fn exec(args)` callback runs on every
invocation before parsing, so it still runs for help and parse failures. After
parsing succeeds, Gander calls each selected command in root-to-leaf order. A
selected group callback runs even when no child command is selected.