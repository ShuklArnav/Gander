# API reference

## Command construction

### `CLI<T>(name, desc?)`

Creates the root command and builds its nested command tree by reflecting over
enum variant fields. Every command variant must declare an `arguments` field
of type `ArgumentSchema`; use `arguments([])` when it takes no arguments.
`ArgumentSchema` is a fixed-size view over declaration-order argument
declarations; handler values are separate `ArgumentValues` dictionaries.

```goose
let cli .= gander::CLI<CLI>("my-tool", "Example CLI");
```

### `command(command, name, shortdesc?, desc?)`

Adds a subcommand to an existing command.

## Command metadata

Each command's `arguments` field is an `ArgumentSchema`: a fixed-size view
over a declaration-order argument list. Use `arguments` to build one from
declaration helpers; declaration order also sets positional order:

```goose
enum CLI {
    serve {
        const arguments: ArgumentSchema = arguments([
            positional<const u8[:]>("input"),
            option<i64>("port", 8080),
            flag("verbose"),
        ]),
    },
}
```

The resulting `ArgumentValues` passed to a command handler is also a
dictionary keyed by argument name:

```goose
fn exec(_: CLI.serve, args: ArgumentValues) {
    print(gander::get<const u8[:]>(args, "input"), " ",
        gander::get<i64>(args, "port"), " ",
        gander::get<bool>(args, "verbose"));
}
```

`Argument` is the uniform tagged declaration record returned by the helpers.
`ArgumentSchema` contains a `count` and an `items` view of `Argument`
declarations. It is not itself a dictionary and does not provide dictionary
mutators. `ArgumentValues` is the name-keyed
`dictionary<const u8[:], ArgumentValue>` passed to handlers.

### `arguments(specs)`

Builds an `ArgumentSchema` from an array of `Argument` declarations. It rejects
duplicate names, copies the declarations into pooled storage, and returns a
fixed-size view. Positional arguments retain their declaration order.

### `positional<T>(name, desc?)`

Creates a required positional argument of type `T`.

### `positional<T>(name, value, desc?)`

Creates a positional argument whose value defaults when omitted. A text default
uses this three-argument form so it is not read as a description.

### `option<T>(name, desc?)`

Creates a required value option of type `T`.

### `option<T>(name, value, desc?)`

Creates a value option with a default. A text default uses this three-argument
form so it is not read as a description.

### `flag(name, desc?)`

Creates an optional boolean flag. It defaults to `false`.

The built-in value types are `const u8[:]`, `bool` (`true` or `false`), and
`i64`. Any other type is a custom argument type. Command handlers take
`ArgumentValues`; read values by name with the generic accessor:

- `get<const u8[:]>(values, name)` returns a text value.
- `get<bool>(values, name)` returns a boolean value.
- `get<i64>(values, name)` returns an integer value.
- `get<T>(values, name)` converts a custom value with a global
  `fn parse(const u8[:]) -> T`.
- `get<T>(values, name, parser)` converts a custom value with `parser`, which
  can be any function with the signature `fn(const u8[:]) -> T`.
- `isProvided(values, name)` reports whether the value was explicitly
  supplied, even if it has a default.

The older `getText`, `getBoolean`, and `getInteger` accessors remain available
for the built-in types. All accessors fail for an unknown name; the built-in
typed accessors also fail when the stored value does not match the requested
type. Commands without arguments use `arguments([])` to create an empty schema.

### Custom argument types

Declare a custom positional or option with the same helpers:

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
            option<Endpoint>("fallback", "HOST:PORT"),
        ]),
    },
}

fn exec(_: CLI.connect, args: ArgumentValues) {
    let endpoint = gander::get<Endpoint>(args, "endpoint");
    print(endpoint.host, ":", endpoint.port);
}
```

Use `get<Endpoint>(args, "endpoint", parseEndpoint)` when the conversion
function has another name or is declared in a namespace. Custom values are
recorded as text and are not validated during parsing beyond their presence;
the conversion function runs when the handler reads the value. A custom default
is stored through its text form with `str`, so define a `format` overload for
the type when the default should parse back predictably.

## Running and parsing

The root `fn exec(args)` callback runs on every invocation, before parsing, so
it also runs for `--help` and parse failures. It takes a generic argument and
no command value.

### `run<T>(command)`

Runs the default parser with process arguments.

### `run<T>(command, args)`

Runs the default parser with an explicit argument list.

### `run<T, F>(command, parser)` and `run<T, F>(command, args, parser)`

Runs a custom compile-time parser function. The parser must return `bool` and
has the signature `fn(Command&, u8[:][:]) -> bool`.

### `parse(command, args)`

Runs the default parser against an argument list, validates required values
and conversions, and records the selected commands and raw values for dispatch.

### `parseError()`

Returns the current parse error text.

Handlers receive an `ArgumentValues` dictionary instead.
The root callback has the form `fn exec(args)`.