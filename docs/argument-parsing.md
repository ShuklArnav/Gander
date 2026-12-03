# Argument parsing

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

`ArgumentSchema` is a fixed-size view over a declaration-order argument list.
Resolved handler values are a name-keyed dictionary.

## Declaring arguments

Declare each command's arguments in its `arguments` field. `arguments` checks
the declarations, copies them into pooled storage, and returns an
`ArgumentSchema` view:

```goose
enum CLI {
    serve {
        const arguments: ArgumentSchema = arguments([
            positional<const u8[:]>("input"),
            option<i64>("port", "Listening port"),
            flag("verbose"),
        ]),
    },
}

fn exec(_: CLI.serve, args: ArgumentValues) {
    print(gander::get<const u8[:]>(args, "input"), " ",
        gander::get<i64>(args, "port"), " ",
        gander::get<bool>(args, "verbose"));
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
`get<T>(values, name)`: `get<const u8[:]>`, `get<bool>`, and `get<i64>` cover
the built-in types, while any other `T` is a custom type converted from the
recorded text. `isProvided(values, name)` indicates explicit presence,
including when a value has a default. The older `getText`, `getBoolean`, and
`getInteger` accessors remain available. All accessors fail for an unknown
name; the built-in typed accessors also fail when the stored type does not
match. If a value option or positional has no default, it is required.
Commands with no arguments use `gander::arguments([])`.

## Custom argument types

Declare a custom positional or option with the same helpers and read it with
`get<T>`. A global parser named `parse` is used by the two-argument form:

```goose
import std;

struct Endpoint { host: const u8[:], port: i64 }

fn parse(text: const u8[:]) -> Endpoint {
    let parts = split(text, ':');
    let port, ok = parse_int(parts[1]);
    assert(ok);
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

Use the three-argument form for any other parser name:
`get<Endpoint>(args, "endpoint", parseEndpoint)`. Custom values are recorded as
text and converted when the handler reads them. A custom default is stored
through its text form with `str`, so define a `format` overload for a type whose
default should parse back predictably.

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