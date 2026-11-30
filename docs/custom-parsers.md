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
the invocation and suppresses callbacks. The default parser and custom parser
overloads both support explicit argument lists:

```goose
cli.run<CLI>(["tool", "serve", "--port=8080", "public"], custom_parser);
```

## Parser state

Custom parsers can use the public state helpers to record raw input. Typed
conversion and required-argument validation still run before any handler:

- `record_command(command)` records a selected command for dispatch.
- `record_option(command, name, value)` records a value option.
- `record_flag(command, name)` records a flag.
- `record_positional(command, index, value)` records a positional.
- `set_parse_error(message)` records a parse failure.
- `request_help(command)` requests help output without callbacks.

On successful parsing without a help request, Gander invokes the root callback
once, followed by callbacks for commands recorded with `record_command`, in
root-to-leaf order. Each command handler receives its declared arguments
record, for example `fn exec(_: CLI.serve, args: ServeArgs)`. Record a selected
group command even if no child is selected; its callback still runs.

If a custom parser returns `false` and does not set an error, Gander reports
`Argument parsing failed`.

The raw parser helpers do not bypass the command's schema: required values
must be recorded, and values are converted to their declared types before
dispatch. Use `gander::parse(command, args)` when a custom parser only needs to
wrap or adjust the default parser.
