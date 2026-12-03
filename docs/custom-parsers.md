# Custom parsers

The default parser can be replaced with a compile-time function value:

```goose
fn customParser(command: gander::Command&, args: u8[:][:]) -> bool {
    gander::parse(command, args)
}

cli.run<CLI>(customParser);
```

The function signature is:

```goose
fn(Command&, u8[:][:]) -> bool
```

It receives the command tree and an argument copy. Returning `false` rejects
the invocation and suppresses command callbacks. The root callback still runs.
The default parser and custom parser overloads both support explicit argument
lists:

```goose
cli.run<CLI>(["tool", "serve", "--port=8080", "public"], customParser);
```

`ArgumentSchema` is a fixed-size view over a declaration-order argument list;
`ArgumentValues` remains the name-keyed dictionary passed to handlers.

## Parser state

Custom parsers can use the public state helpers to record raw input. Typed
conversion and required-argument validation still run before any handler:

- `recordCommand(command)` records a selected command for dispatch.
- `recordOption(command, name, value)` records a value option.
- `recordFlag(command, name)` records a flag.
- `recordPositional(command, index, value)` records a positional.
- `setParseError(message)` records a parse failure.
- `requestHelp(command)` requests help output without command callbacks.

The root `fn exec(args)` callback runs on every invocation before parsing, so
it also runs when a custom parser fails or requests help. On successful parsing
without a help request, Gander calls the callbacks for commands recorded with
`recordCommand`, in root-to-leaf order. Each command handler receives its
declared arguments as an `ArgumentValues` dictionary keyed by argument name:

```goose
fn exec(_: CLI.serve, values: ArgumentValues) {
    print(gander::get<const u8[:]>(values, "directory"));
    if gander::isProvided(values, "directory") {
        print(" was supplied");
    }
}
```

Use `get<T>` to read a converted value and `isProvided` to check whether it was
explicitly supplied. The built-in types are `const u8[:]`, `bool`, and `i64`;
the older `getText`, `getBoolean`, and `getInteger` accessors remain available.
Any other `T` is a custom type converted from the recorded text by a global
`fn parse(const u8[:]) -> T`, or by the function value passed as a third
argument: `get<T>(values, name, parser)`. All accessors fail for unknown names;
the built-in typed accessors also fail on type mismatches. Record a selected
group command even if no child is selected; its callback still runs.

If a custom parser returns `false` and does not set an error, Gander reports
`Argument parsing failed`.

The raw parser helpers do not bypass the command's schema: recorded options
and flags must be declared with the matching kind, recorded positionals must
be within the declared range, and each argument record must belong to a
selected command. Required values must be recorded, and values are converted
to their declared types before dispatch. Use `gander::parse(command, args)`
when a custom parser only needs to wrap or adjust the default parser.