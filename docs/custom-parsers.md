# Custom parsers

The default parser can be replaced with a compile-time function value:

```goose
fn custom_parser(command: gander::Command&, args: u8[:][:]) -> bool {
    gander::parse(command, args)
}

gander::run<CLI>(cli, custom_parser);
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
cli.run<CLI>(["tool", "serve", "--port=8080", "public"], custom_parser);
```

`ArgumentSchema` is a fixed-size view over a declaration-order argument list;
`ArgumentValues` remains the name-keyed dictionary passed to handlers.

## Parser state

Custom parsers can use the public state helpers to record raw input. Typed
conversion and required-argument validation still run before any handler:

- `record_command(command)` records a selected command for dispatch.
- `record_option(command, name, value)` records a value option.
- `record_flag(command, name)` records a flag.
- `record_positional(command, index, value)` records a positional.
- `set_parse_error(message)` records a parse failure.
- `request_help(command)` requests help output without command callbacks.

The root `fn exec(args)` callback runs on every invocation before parsing, so
it also runs when a custom parser fails or requests help. On successful parsing
without a help request, Gander calls the callbacks for commands recorded with
`record_command`, in root-to-leaf order. Each command handler receives its
declared arguments as an `ArgumentValues` dictionary keyed by argument name:

```goose
fn exec(_: CLI.serve, values: gander::ArgumentValues) {
    print(gander::get_text(values, "directory"));
    if gander::is_provided(values, "directory") {
        print(" was supplied");
    }
}
```

Use `get_text`, `get_boolean`, or `get_integer` to read a converted value, and
`is_provided` to check whether it was explicitly supplied. All accessors fail
for unknown names; typed value accessors also fail on type mismatches. Record
a selected group command even if no child is selected; its callback still runs.

If a custom parser returns `false` and does not set an error, Gander reports
`Argument parsing failed`.

The raw parser helpers do not bypass the command's schema: recorded options
and flags must be declared with the matching kind, recorded positionals must
be within the declared range, and each argument record must belong to a
selected command. Required values must be recorded, and values are converted
to their declared types before dispatch. Use `gander::parse(command, args)`
when a custom parser only needs to wrap or adjust the default parser.
