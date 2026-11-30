# Building a CLI

Import Gander, declare an enum for the root command, and use enum fields to
describe nested commands and arguments.

```goose
import gander from "..";

enum CLI {
    serve {
        shortdesc: const u8[:] = "Serve a directory",
        desc:      const u8[:] = "Start the local server",
        arguments: gander::ArgumentSchema = gander::arguments([
            gander::positional<const u8[:]>("directory"),
            gander::flag("verbose"),
        ]),
    },
}

fn exec(_: CLI) {
    print("Starting Gander");
}

fn exec(_: CLI.serve, args: gander::ArgumentValues) {
    print("Serving ", gander::get_text(args, "directory"), " verbose=",
        gander::get_boolean(args, "verbose"));
}

fn main() {
    let cli .= gander::CLI<CLI>("my-tool", "Example CLI");
    gander::run<CLI>(cli);
}
```

`ArgumentSchema` is a fixed-size view over name-keyed slots. Handler values
are passed separately as the `ArgumentValues` dictionary.

## Enum fields

- `shortdesc` sets the short command description.
- `desc` sets the long command description.
- `commands` names an enum containing nested command variants.
- `arguments` contains an `ArgumentSchema` view over name-keyed slots built
  from declaration helpers. The order of declarations sets positional order.

Variant names become command names without conversion.

Value types are declared in the helper's type parameter. `positional<T>` and
`option<T>` are required; `positional_default<T>` and `option_default<T>` take
a typed default. `flag` creates a boolean that defaults to `false`. Supported
types are `const u8[:]`, `bool`, and `i64`. Handlers take
`gander::ArgumentValues` and read values by name with `get_text`,
`get_boolean`, and `get_integer`; use `is_provided` to distinguish explicit
values from defaults. All accessors fail for unknown names; typed value
accessors also fail on type mismatches. For a command without arguments, declare
`arguments: gander::ArgumentSchema = gander::arguments([])`.

## Nested commands

```goose
enum CLI {
    project {
        shortdesc: const u8[:] = "",
        desc:      const u8[:] = "",
        arguments: gander::ArgumentSchema = gander::arguments([]),
        commands:  ProjectCommands,
    },
}

enum ProjectCommands {
    start {
        shortdesc: const u8[:] = "Start a project",
        desc:      const u8[:] = "",
        arguments: gander::ArgumentSchema = gander::arguments([]),
    },
}

fn exec(_: CLI.project, _args: gander::ArgumentValues) {}
fn exec(_: ProjectCommands.start, _args: gander::ArgumentValues) {}
```

The root callback keeps the form `fn exec(_: CLI)`. After parsing and typed
conversion succeed without a help request, Gander calls it exactly once, then
calls each selected command callback in root-to-leaf order. A selected group
callback runs even when no child command is selected. Help requests and parse
or conversion failures skip all callbacks. A group positional with a default
can be omitted before a child command; a matching child command name wins
over remaining optional positionals.

Define an `exec` overload for the root enum and for each command variant
intended to run. Command handlers take `ArgumentValues` as a second parameter,
including an empty dictionary when they declare no arguments.
