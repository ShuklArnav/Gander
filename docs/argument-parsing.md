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

## Declaring arguments

Put each command's arguments in a struct on its enum variant:

```goose
struct ServeArgs {
    input: gander::Argument<const u8[:]> =
        gander::positional<const u8[:]>("input"),
    port: gander::Argument<i64> =
        gander::option<i64>("port", "Listening port"),
    verbose: gander::Argument<bool> = gander::flag("verbose"),
}

enum CLI {
    serve {
        arguments: ServeArgs = ServeArgs { .. },
    },
}

fn exec(_: CLI.serve, args: ServeArgs) {
    print(args.input.value, " ", args.port.value, " ", args.verbose.value);
}
```

Use `positional<T>(name, desc?)` for a required positional and
`positional_default<T>(name, default, desc?)` for a positional with a default.
Use `option<T>(name, desc?)` for a required value option and
`option_default<T>(name, default, desc?)` for a value option with a default.
`flag(name, desc?)` declares a boolean flag that defaults to `false`.

The supported value types are `const u8[:]`, `bool`, and `i64`. Boolean
options accept `true` or `false`. Handlers receive the command's argument
record as a second parameter and read converted values from
`args.field.value`; `args.field.provided` indicates explicit presence. If a
value option or positional has no default, it is required. Commands with no
arguments use `gander::EmptyArguments`.

## Parsing forms

- `--verbose` sets a flag.
- `--port 8080` sets an option from the next token.
- `--port=8080` sets an option from the same token.
- `--` ends option parsing; remaining tokens are handled as positionals.
- `-h` or `--help` displays help for the current command.

Positionals are supplied in the order of their fields in the argument record.
A defaulted group positional can be omitted before a child command; a matching
child command name takes precedence over remaining optional positionals.

Unknown options, flags with values, missing required values, invalid typed
values, and extra positionals are errors. A parse or conversion failure
prints an error and command help and suppresses every callback. A help request
also skips callbacks. After parsing succeeds, the root callback runs once,
followed by callbacks for selected commands in root-to-leaf order. A selected
group callback runs even when no child command is selected.
