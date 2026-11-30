# API reference

## Command construction

### `CLI<T>(name, desc?)`

Creates the root command and builds its nested command tree by reflecting over
enum variant fields. Every command variant must declare an `arguments` field
of type `ArgumentSchema`; use `arguments([])` when it takes no arguments.
`ArgumentSchema` is a fixed-size view over name-keyed slots; handler values
are separate `ArgumentValues` dictionaries.

```goose
let cli .= gander::CLI<CLI>("my-tool", "Example CLI");
```

### `command(command, name, shortdesc?, desc?)`

Adds a subcommand to an existing command.

## Command metadata

Each command's `arguments` field is an `ArgumentSchema`: a fixed-size view
over pooled slots copied from a name-keyed dictionary. Use `arguments` to
build one from declaration helpers; declaration order also sets positional
order:

```goose
enum CLI {
    serve {
        arguments: gander::ArgumentSchema = gander::arguments([
            gander::positional<const u8[:]>("input"),
            gander::option_default<i64>("port", 8080),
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
`ArgumentSchema` contains a `count` and a `slots` view of
`ArgumentSchemaSlot` entries. It is not itself a dictionary and does not
provide dictionary mutators. `ArgumentValues` is the name-keyed
`dictionary<const u8[:], Argument>` passed to handlers.

### `arguments(specs)`

Builds an `ArgumentSchema` from an array of `Argument` declarations. It first
inserts declarations into a name-keyed dictionary, rejects duplicate names,
then copies the dictionary hash slots into pooled storage and returns a
fixed-size view. Positional arguments retain their declaration order.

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
The root callback keeps the form `fn exec(_: CLI)`.
