# Argument parsing

Gander's default parser reads `args()` and parses the first token after the
executable name as a root command.

```goose
gander::run<CLI>(cli);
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
        arguments: gander::ArgumentSchema = gander::arguments([
            gander::positional<const u8[:]>("input"),
            gander::option<i64>("port", "Listening port"),
            gander::flag("verbose"),
        ]),
    },
}

fn exec(_: CLI.serve, args: gander::ArgumentValues) {
    print(gander::get_text(args, "input"), " ",
        gander::get_integer(args, "port"), " ",
        gander::get_boolean(args, "verbose"));
}
```

Use `positional<T>(name, desc?)` for a required positional and the
`positional<T>(name, value, desc?)` overload for a positional with a default.
Use `option<T>(name, desc?)` for a required value option and the
`option<T>(name, value, desc?)` overload for a value option with a default.
`flag(name, desc?)` declares a boolean flag that defaults to `false`. A text
default uses the three-argument form so it is not read as a description.

The supported value types are `const u8[:]`, `bool`, and `i64`. Boolean
options accept `true` or `false`. Handlers receive the command's resolved
values as an `ArgumentValues` dictionary. Read converted values with
`get_text(values, name)`, `get_boolean(values, name)`, or
`get_integer(values, name)`; `is_provided(values, name)` indicates explicit
presence, including when a value has a default. All accessors fail for an
unknown name; typed value accessors also fail when the stored type does not
match. If a value option or positional has no default, it is required.
Commands with no arguments use `gander::arguments([])`.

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
