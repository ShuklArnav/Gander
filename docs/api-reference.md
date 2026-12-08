# API reference

> [!NOTE]
> Gander separates parsing from validation. Parsing recognizes token syntax;
> validation binds the ordered parse result to commands, arguments, defaults,
> and value types. The parser API is being redesigned around this boundary. See
> [Philosophy](philosophy.md) and
> [Repository direction](../REPOSITORY_DIRECTION.md).

## Command construction

### `CLI<T>(name, desc?)`

Creates the root command and builds its nested command tree by reflecting over
enum variant fields. Every command variant must declare an `arguments` field
of type `Argument[:]`; use `arguments([])` when it takes no arguments.
`arguments([ ... ])` returns a declaration-order `Argument[:]` list; handler
values are separate `ArgumentValues` dictionaries.

```goose
let cli .= gander::CLI<CLI>("my-tool", "Example CLI");
```

### `command(command, name, shortdesc?, desc?)`

Adds a subcommand to an existing command.

## Command metadata

Each command's `arguments` field is a declaration-order `Argument[:]` list.
Use `arguments` to build one from declaration helpers; declaration order also
sets positional order:

```goose
enum CLI {
    serve {
        const arguments: Argument[:] = arguments([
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
    print(args.getArg<const u8[:]>("input"), " ",
        args.getArg<i64>("port"), " ",
        args.getArg<bool>("verbose"));
}
```

`Argument` is the uniform tagged declaration record returned by the helpers.
An argument list is an `Argument[:]`, not a dictionary, and does not provide
dictionary mutators. `ArgumentValues` is the name-keyed
`dictionary<const u8[:], ArgumentValue>` passed to handlers.

### `arguments(args)`

Builds a declaration-order `Argument[:]` from an array of `Argument`
declarations. It rejects duplicate names and copies the declarations into
pooled storage. Positional arguments retain their declaration order.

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

- `getArg<const u8[:]>(values, name)` returns a text value.
- `getArg<bool>(values, name)` returns a boolean value.
- `getArg<i64>(values, name)` returns an integer value.
- `getArg<T>(values, name)` converts a custom value with a
  `fn validation::parse(text: const u8[:], _: T) -> T` overload.
- `getArg<T>(values, name, parser)` converts a custom value with `parser`, which
  can be any function with the signature `fn(const u8[:], T) -> T`.
- `isProvided(values, name)` reports whether the value was explicitly
  supplied, even if it has a default.

All accessors fail for an unknown name, and the typed accessors fail when the
stored text cannot be converted. Commands without arguments use `arguments([])`
to create an empty argument list.

### Custom argument types

Declare a custom positional or option with the same helpers:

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
            option<Endpoint>("fallback", "HOST:PORT"),
        ]),
    },
}

fn exec(_: CLI.connect, args: ArgumentValues) {
    let endpoint = args.getArg<Endpoint>("endpoint");
    print(endpoint.host, ":", endpoint.port);
}
```

Use `getArg<Endpoint>(args, "endpoint", parseEndpoint)` when the conversion
function has another name or is declared in a namespace. Custom values are
recorded as text and are not validated during parsing beyond their presence;
the conversion function runs when the handler reads the value. A custom default
is stored through its text form with `repr`, so define
`fn validation::repr(value: T) -> u8[>..]` for the type when the default should
parse back predictably.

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