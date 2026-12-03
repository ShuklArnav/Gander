# Building a CLI

Import Gander, declare an enum for the root command, and use enum fields to
describe nested commands and arguments.

```goose
import gander from "https://github.com/ShuklArnav/Gander@v1.0.0";

enum CLI {
    serve {
        const shortdesc: u8[:] = "Serve a directory",
        const desc:      u8[:] = "Start the local server",
        const arguments: ArgumentSchema = arguments([
            positional<const u8[:]>("directory"),
            flag("verbose"),
        ]),
    },
}

fn exec(args) {
    print("Starting Gander");
}

fn exec(_: CLI.serve, args: ArgumentValues) {
    print("Serving ", gander::get<const u8[:]>(args, "directory"), " verbose=",
        gander::get<bool>(args, "verbose"));
}

fn main() {
    let cli .= gander::CLI<CLI>("my-tool", "Example CLI");
    cli.run<CLI>();
}
```

`ArgumentSchema` is a fixed-size view over declaration-order argument
declarations. Handler values are passed separately as the `ArgumentValues`
dictionary.

## Enum fields

- `shortdesc` sets the short command description.
- `desc` sets the long command description.
- `commands` names an enum containing nested command variants.
- `arguments` contains an `ArgumentSchema` view over a declaration-order
  argument list built from declaration helpers. The order of declarations sets
  positional order.

Variant names become command names without conversion.

Value types are declared in the helper's type parameter. `positional<T>` and
`option<T>` are required when called with a name and optional description; the
`positional<T>(name, value, desc?)` and `option<T>(name, value, desc?)`
overloads take a typed default. `flag` creates a boolean that defaults to
`false`. A text default uses the three-argument form so it is not read as a
description. The built-in types are `const u8[:]`, `bool`, and `i64`. Handlers
take `ArgumentValues` and read values by name with `get<T>`: use
`get<const u8[:]>`, `get<bool>`, or `get<i64>` for built-in values, and
`get<T>` for a custom type. Use `isProvided` to distinguish explicit values
from defaults. The older `getText`, `getBoolean`, and `getInteger` accessors
remain available. All accessors fail for unknown names; the built-in typed
accessors also fail on type mismatches. For a command without arguments, declare
`arguments: ArgumentSchema = arguments([])`.

Custom types are converted from the recorded text by a global
`fn parse(const u8[:]) -> T` when read with the two-argument `get<T>`. Pass a
different parser as a function value for the three-argument form:
`gander::get<Endpoint>(args, "endpoint", parseEndpoint)`. A custom default is
stored through its text form, so define a `format` overload when the default
must parse back predictably.

## Nested commands

```goose
enum CLI {
    project {
        const shortdesc: u8[:] = "",
        const desc:      u8[:] = "",
        const arguments: ArgumentSchema = arguments([]),
        const commands:  ProjectCommands,
    },
}

enum ProjectCommands {
    start {
        const shortdesc: u8[:] = "Start a project",
        const desc:      u8[:] = "",
        const arguments: ArgumentSchema = arguments([]),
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