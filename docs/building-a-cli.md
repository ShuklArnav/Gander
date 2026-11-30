# Building a CLI

Import Gander, declare an enum for the root command, and use enum fields to
describe nested commands and arguments.

```goose
import gander from "..";

struct ServeArgs {
    directory: gander::Argument<const u8[:]> =
        gander::positional<const u8[:]>("directory"),
    verbose: gander::Argument<bool> = gander::flag("verbose"),
}

enum CLI {
    serve {
        shortdesc: const u8[:] = "Serve a directory",
        desc:      const u8[:] = "Start the local server",
        arguments: ServeArgs = ServeArgs { .. },
    },
}

fn exec(_: CLI) {
    print("Starting Gander");
}

fn exec(_: CLI.serve, args: ServeArgs) {
    print("Serving ", args.directory.value, " verbose=", args.verbose.value);
}

fn main() {
    let cli .= gander::CLI<CLI>("my-tool", "Example CLI");
    gander::run<CLI>(cli);
}
```

## Enum fields

- `shortdesc` sets the short command description.
- `desc` sets the long command description.
- `commands` names an enum containing nested command variants.
- `arguments` names the command's argument-record struct. Each field in the
  struct has type `gander::Argument<T>` and is initialized by an argument
  declaration helper.

Variant names become command names without conversion.

Value types are declared in the helper's type parameter. `positional<T>` and
`option<T>` are required; `positional_default<T>` and `option_default<T>` take
a typed default. `flag` creates a boolean that defaults to `false`. Supported
types are `const u8[:]`, `bool`, and `i64`. Handlers read values from
`args.field.value`; `args.field.provided` distinguishes explicit values from
defaults. For a command without arguments, declare
`arguments: gander::EmptyArguments = gander::EmptyArguments {}`.

## Nested commands

```goose
enum CLI {
    project {
        shortdesc: const u8[:] = "",
        desc:      const u8[:] = "",
        commands:  ProjectCommands,
        arguments: gander::EmptyArguments = gander::EmptyArguments {},
    },
}

enum ProjectCommands {
    start {
        shortdesc: const u8[:] = "Start a project",
        desc:      const u8[:] = "",
        arguments: gander::EmptyArguments = gander::EmptyArguments {},
    },
}

fn exec(_: CLI.project, _args: gander::EmptyArguments) {}
fn exec(_: ProjectCommands.start, _args: gander::EmptyArguments) {}
```

The root callback keeps the form `fn exec(_: CLI)`. After parsing and typed
conversion succeed without a help request, Gander calls it exactly once, then
calls each selected command callback in root-to-leaf order. A selected group
callback runs even when no child command is selected. Help requests and parse
or conversion failures skip all callbacks. A group positional with a default
can be omitted before a child command; a matching child command name wins
over remaining optional positionals.

Define an `exec` overload for the root enum and for each command variant
intended to run. Command handlers now take the arguments record as a second
parameter, including an empty record when they declare no arguments.
