# Building a CLI

Import Gander, declare an enum for the root command, and use enum fields to
describe nested commands and arguments.

> For the principles behind Gander's defaults and extension points, see
> [Philosophy](philosophy.md).

```goose
import gander from "https://github.com/ShuklArnav/Gander@latest";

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

fn exec(args) {
    print("Starting Gander");
}

fn exec(_: CLI.serve, args: ArgumentValues) {
    print("Serving ", args.getArg<const u8[:]>("directory"), " verbose=",
        args.getArg<bool>("verbose"));
}

fn main() {
    let cli .= gander::CLI<CLI>("my-tool", "Example CLI");
    cli.run<CLI>();
}
```

`arguments([ ... ])` returns a declaration-order `Argument[:]` list. Handler
values are passed separately as the `ArgumentValues` dictionary.

## Enum fields

- `shortdesc` sets the short command description.
- `desc` sets the long command description.
- `commands` names an enum containing nested command variants.
- `arguments` contains a declaration-order `Argument[:]` list built from
  declaration helpers. The order of declarations sets positional order.

Variant names become command names without conversion.

Value types are declared in the helper's type parameter. `positional<T>` and
`option<T>` are required when called with a name and optional description; the
`positional<T>(name, value, desc?)` and `option<T>(name, value, desc?)`
overloads take a typed default. `flag` creates a boolean that defaults to
`false`. A text default uses the three-argument form so it is not read as a
description. The built-in types are `const u8[:]`, `bool`, and `i64`. Handlers
take `ArgumentValues` and read values by name with `getArg<T>`: use
`getArg<const u8[:]>`, `getArg<bool>`, or `getArg<i64>` for built-in values,
and `getArg<T>` for a custom type. Use `isProvided` to distinguish explicit
values from defaults. All accessors fail for unknown names, and the typed
accessors fail when the stored text cannot be converted. For a command without
arguments, declare `arguments: Argument[:] = arguments([])`.

Custom types are converted from the recorded text by a
`fn validation::parse(text: const u8[:], _: T) -> T` overload when read with the
two-argument `getArg<T>`. Pass a different parser as a function value for the
three-argument form: `args.getArg<Endpoint>("endpoint", parseEndpoint)`. A
custom default is stored through its text form, so define
`fn validation::repr(value: T) -> u8[>..]` when the default must parse back
predictably.

## Nested commands

```goose
enum CLI {
    project {
        const shortdesc: u8[:] = "",
        const desc:      u8[:] = "",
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

fn exec(_: CLI.project, _args: ArgumentValues) {}
fn exec(_: ProjectCommands.start, _args: ArgumentValues) {}
```

The root callback has the form `fn exec(args)` and runs on every invocation,
before parsing, so it also runs for help and parse failures. After parsing and
typed conversion succeed without a help request, Gander calls each selected
command callback in root-to-leaf order. A selected group callback runs even when
no child command is selected. Parse or conversion failures display output and
skip the command callbacks. A group positional with a default can be omitted
before a child command; a matching child command name wins over remaining
optional positionals.

Define a root `fn exec(args)` overload and an `exec` overload for each command
variant intended to run. Command handlers take `ArgumentValues` as a second
parameter, including an empty dictionary when they declare no arguments.