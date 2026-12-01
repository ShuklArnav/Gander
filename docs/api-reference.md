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
        arguments: gander::ArgumentSchema = gander::arguments([
            gander::positional<const u8[:]>("input"),
            gander::option<i64>("port", 8080),
            gander::flag("verbose"),
        ]),
    },
}
```

The resulting `ArgumentValues` passed to a command handler is also a
dictionary keyed by argument name:

```goose
fn exec(_: CLI.serve, args: gander::ArgumentValues) {
    print(gander::get_text(args, "input"), " ",
        gander::get_integer(args, "port"), " ",
        gander::get_boolean(args, "verbose"));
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

The supported value types are `const u8[:]`, `bool` (`true` or `false`), and
`i64`. A defaulted argument retains its default when omitted. Command handlers
take `ArgumentValues`; use the following accessors to retrieve a value by
name:

- `get_text(values, name)` returns a text value.
- `get_boolean(values, name)` returns a boolean value.
- `get_integer(values, name)` returns an integer value.
- `is_provided(values, name)` reports whether the value was explicitly
  supplied, even if it has a default.

All accessors fail for an unknown name; the typed value accessors also fail
when the stored value does not match the requested type. Commands without
arguments use `gander::arguments([])` to create an empty schema.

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

### `parse_error()`

Returns the current parse error text.

The old zero-argument command-handler and callback accessor API has been
removed. Handlers receive an `ArgumentValues` dictionary instead.
The root callback has the form `fn exec(args)`.
