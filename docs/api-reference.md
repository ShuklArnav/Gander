# API reference

## Command construction

### `CLI<T>(name, desc?)`

Creates the root command and builds its nested command tree by reflecting over
enum variant fields. Every command variant must declare an `arguments` field;
use `EmptyArguments` when it takes no arguments.

```goose
let cli .= gander::CLI<CLI>("my-tool", "Example CLI");
```

### `command(command, name, shortdesc?, desc?)`

Adds a subcommand to an existing command.

## Command metadata

Each command's `arguments` field is a struct. Its field names become the
named entries in the handler's argument record:

```goose
struct ServeArgs {
    input: gander::Argument<const u8[:]> =
        gander::positional<const u8[:]>("input"),
    port: gander::Argument<i64> =
        gander::option_default<i64>("port", 8080),
    verbose: gander::Argument<bool> = gander::flag("verbose"),
}
```

Attach it to a command variant:

```goose
enum CLI {
    serve {
        arguments: ServeArgs = ServeArgs { .. },
    },
}
```

### `positional<T>(name, desc?)`

Creates a required positional argument of type `T`.

### `positional_default<T>(name, default, desc?)`

Creates a positional argument whose value defaults when omitted.

### `option<T>(name, desc?)`

Creates a required value option of type `T`.

### `option_default<T>(name, default, desc?)`

Creates a value option with a default.

### `flag(name, desc?)`

Creates an optional boolean flag. It defaults to `false`.

The supported value types are `const u8[:]`, `bool` (`true` or `false`), and
`i64`. Each field is a `gander::Argument<T>`. In a handler, read the converted
value with `args.field.value`; `args.field.provided` reports whether it was
explicitly supplied. A defaulted argument retains its default when omitted.
Commands without arguments use `gander::EmptyArguments {}`.

## Running and parsing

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

### `parse_error()`

Returns the current parse error text.

The old zero-argument command-handler and callback accessor API has been
removed. Handlers receive typed argument records instead.
