# Building a CLI

Import Gander and its default argument set, declare an enum for the root
command, and use enum fields to describe nested commands and arguments.

> For the principles behind Gander's defaults and extension points, see
> [Philosophy](philosophy.md).

## A complete CLI

```goose
import gander from "https://github.com/ShuklArnav/Gander@latest";
import gander.defaults;

enum CLI {
    serve {
        const shortdesc: u8[:] = "Serve a directory",
        const desc:      u8[:] = "Start the local server",
        const arguments: Argument[:] = arguments([
            positional<const u8[:]>("directory"),
            flag("verbose"),
        ]),
    },
}

fn exec(ctx: ExecContext&) {
    gander::defaultHandleErrors(ctx);
    gander::defaultHandleHelp(ctx);
    print("Starting Gander");
}

fn exec(_: CLI.serve, ctx: ExecContext&) {
    print("Serving ", ctx.getArg<const u8[:]>("directory"), " verbose=",
        ctx.getArg<bool>("verbose"));
}

fn main() {
    let cli .= gander::CLI<CLI>("my-tool", "Example CLI");
    cli.run<CLI>();
}
```

`arguments([ ... ])` returns a declaration-order `Argument[:]`. The root `exec`
callback runs after parsing on every invocation. Call the default handlers to
print errors or help and stop command callbacks; omit them to handle those cases
yourself.

## Parser variants

`parsing::parsers` is supplied by a preset such as `import gander.defaults;` or
declared by the program. Each variant names a token syntax.
`import gander.defaults;` provides the default `parsing::parsers` enum with
`flag`, `option`, `positional`, and `sentinel`; the `sentinel` variant carries
its marker in its payload.

Add a variant to use an extension. A custom parser set imports the individual
`gander.parsers.*` files it needs and `gander.validators`, then defines its own
`parsing::parsers` enum. Each extension supplies a declaration helper and a
`parsing::parser` overload; see [Custom parsers](custom-parsers.md).

## Enum fields

- `shortdesc` sets the short command description.
- `desc` sets the long command description.
- `aliases` lists optional extra command names. The variant name is canonical
  and always first. Use a fixed-capacity slice such as
  `const aliases: const u8[:][..4] = ["s", "srv"],`; siblings must not collide,
  and aliases cannot start with `-`.
- `commands` names an enum containing nested command variants.
- `arguments` contains a declaration-order `Argument[:]` list built from
  declaration helpers. The order of declarations sets positional order.

Variant names become canonical command names without conversion. A token that
matches a command alias selects the same variant and runs the same `exec`
callback.

Value types are declared in the helper's type parameter. `positional<T>` and
`option<T>` are required when called with a name and optional description; the
`positional<T>(name, value, desc?)` and `option<T>(name, value, desc?)`
overloads take a typed default. `flag` creates a boolean that defaults to
`false`. A text default uses the three-argument form so it is not read as a
description.

`flag` and `option` also accept a name list, for example
`flag(["all", "a"], "Include everything")` or
`option<i64>(["port", "p"], 8080, "Listening port")`. The first name is
canonical and the rest are aliases. Names are bare identifiers: one-character
names map to `-x`, longer names map to `--name`, and matching accepts every
name in the list. `positional` and `sentinel` keep a single name. Duplicate
names on one command are rejected, as are names starting with `-` and the
reserved help names `h` and `help`.

Handlers take `ExecContext&` and read command values by canonical name with
`getArg<T>`. Use `getArg<const u8[:]>`, `getArg<bool>`, or `getArg<i64>` for
built-in values, and `getArg<T>` for a custom type. Use `getSource` to
distinguish commandline values from defaults; it returns
`gander::ArgumentSource.commandline`, `gander::ArgumentSource.default`, or
`gander::ArgumentSource.unset`. Parsing an alias records the value under the
canonical name; looking up an alias with `getArg` or `getSource` reports
unknown/unset. A child command reads ancestor values through `ctx.parent` or
`ctx.findRoot()`. `getArg` returns `T, bool`; the trailing `bool` is false when
the name is unknown or unset, or when stored text cannot be converted. In a
single-value context the first result is returned, so
`let port = ctx.getArg<i64>("port")` still works. Unknown names do not abort.
For a command without arguments, declare
`arguments: Argument[:] = arguments([])`.

Custom types are converted from recorded text by a
`fn validation::parse(text: const u8[:], _: T) -> T, bool` overload when read
with the two-argument `getArg<T>`. Built-in text is checked before callbacks by
`fn validation::validate(text: const u8[:], _: T) -> bool`; custom types report
validity through the trailing `bool` of `validation::parse`. Pass a different
parser as a function value for the conversion form:
`ctx.getArg<Endpoint>("endpoint", parseEndpoint)`. A custom default is stored
through its text form, so define `fn validation::repr(value: T) -> u8[>..]`
when the default must parse back predictably.

## Root and ancestor arguments

The third parameter to `CLI<T>` declares root arguments. They are parsed only
before a subcommand is selected. Each callback owns its own command's values;
descendant callbacks reach the root's values through the context chain:

```goose
let cli .= gander::CLI<CLI>(
    "my-tool",
    "Example CLI",
    arguments([option<const u8[:]>("profile", "dev", "Configuration profile")]),
);
```

```goose
cli.run<CLI>(["my-tool", "--profile", "prod", "serve", "public"]);
```

Inside `serve`, `ctx.parent.getArg<const u8[:]>("profile")` returns `"prod"`
when `serve` is a direct child of the root. For deeper nesting, walk `parent`
or call `ctx.findRoot()`. Placing `--profile` after `serve` is an
unknown-option error, because only the child schema is active then.

## Nested commands

```goose
enum CLI {
    project {
        const shortdesc: u8[:] = "",
        const desc:      u8[:] = "",
        const aliases:   const u8[:][..4] = ["p", "prj"],
        const arguments: Argument[:] = arguments([]),
        const commands:  ProjectCommands,
    },
}

enum ProjectCommands {
    start {
        const shortdesc: u8[:] = "Start a project",
        const desc:      u8[:] = "",
        const arguments: Argument[:] = arguments([]),
    },
}

fn exec(ctx: ExecContext&) {
    gander::defaultHandleErrors(ctx);
    gander::defaultHandleHelp(ctx);
}

fn exec(_: CLI.project, _ctx: ExecContext&) {}
fn exec(_: ProjectCommands.start, _ctx: ExecContext&) {}
```

The root callback runs on every invocation. After parsing and validation
succeed without a help request or stop, Gander calls each selected command
callback in root-to-leaf order. A selected group callback runs even when no
child command is selected. Matching `p`, `prj`, or `project` selects the same
`CLI.project` variant and runs its callback. Help lists canonical names first
followed by aliases.

Define a root `fn exec(ctx: ExecContext&)` overload and an `exec` overload for
each command variant intended to run. Command handlers take `ExecContext&` as a
second parameter.

## Controlling the lifecycle

The root callback owns error and help policy:

```goose
fn exec(ctx: ExecContext&) {
    gander::defaultHandleErrors(ctx);
    gander::defaultHandleHelp(ctx);
    if gander::shouldStop() { return; }
    print("Starting");
}

fn exec(_: CLI.serve, ctx: ExecContext&) {
    let root = ctx.findRoot();
    if root.getArg<bool>("dry-run") {
        print("dry run");
        gander::stop();
        return;
    }
    // ...
}
```

`stop()` does not abort the callback that calls it. Use `shouldStop()` when code
later in the same callback should be skipped. `gander::exit(code)` ends the
process. Gander never prints, stops, or exits on its own.

## Nested invocations

Callbacks can run another command synchronously with `gander::run<T>`. Read the
root command from `ctx.root`, guard the nullable link, and pass an explicit
argument list:

```goose
recursive fn exec(_: CLI.serve, ctx: ExecContext&) {
    let root = ctx.root;
    assert(root);
    gander::run<CLI>(root, ["my-tool", "serve", "--verbose"]);
    // The caller's context, arguments, and stop state are intact here.
}
```

A nested `run` parses into fresh invocation state, runs its own callbacks, and
then restores the caller's active invocation and stop flag. `stop()` inside a
nested invocation affects only that invocation. The caller's `ctx` and its
`root` and `command` links remain valid after the nested call returns. Invoke
nested runs with an explicit argument list; do not rely on the process-argument
overload inside callbacks.

Nested runs use the same `run<T>` entry point, so callbacks that invoke them
participate in Goose's recursion rules. Mark such callbacks `recursive fn` with
an explicit signature, and keep no growable, variable-size, or other non-fixed
locals or temporaries live across the nested `run`. Store long-lived callback
state in globals or fixed-size values. This also holds for mutually recursive
callback chains.

## Trailing arguments

`sentinel(name, marker, desc?)` captures its marker and every remaining token:

```goose
const arguments: Argument[:] = arguments([
    positional<const u8[:]>("program"),
    sentinel("args", "--@", "Trailing program arguments"),
]);
```

```goose
fn exec(_: CLI.run, ctx: ExecContext&) {
    let tokens, valid = sentinelTokens(ctx.getArg<const u8[:]>("args"));
    assert(valid);
    if ctx.getSource("args") == gander::ArgumentSource.commandline {
        for token in tokens {
            print(token);
        }
    }
}
```

The capture is optional; an absent marker reports
`gander::ArgumentSource.default` and `sentinelTokens` decodes it to an empty
token list. No subcommand can be selected after the marker because every
remaining token is consumed by the sentinel. Declare `sentinel` with its marker
payload in `parsing::parsers`: `sentinel { marker: const u8[:] }`.
