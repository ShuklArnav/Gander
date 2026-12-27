# API reference

> [!NOTE]
> Gander separates parsing from validation. Parsing is the single-pass,
> command-aware token loop. Validation checks required arguments and checks
> built-in value text with `validation::validate`; `validation::parse` converts
> recorded text when a handler reads it. See [Philosophy](philosophy.md) and
> [Repository direction](../REPOSITORY_DIRECTION.md).

## Parser registry

`parsing::parsers` is a compile-time enum in which each variant names one token
syntax. Gander's default parser set is `import gander.defaults;`:

```goose
import gander.defaults;
```

That module imports `parsers/flag.goose`, `parsers/option.goose`,
`parsers/positional.goose`, `parsers/sentinel.goose`, and `validators.goose`,
and defines the default `parsing::parsers` enum:

```goose
enum parsing::parsers {
    flag,
    option,
    positional,
    sentinel { marker: const u8[:] },
}
```

A program with custom variants defines its own `parsing::parsers` enum and
imports the individual parser files it uses plus `gander.validators`, instead
of importing `gander.defaults` (whose enum cannot be extended).

### `parsing::parser` overload

Each argument file supplies one overload:

```goose
fn parsing::parser(
    _:        parsing::parsers.flag,
    argument: gander::Argument,
    ctx:      gander::ParserContext&,
) -> gander::ParserResult
```

The first parameter is the variant value, so a variant may carry metadata. The
second is the declared argument. The third is the parser context.
Dispatch is flat: the core expands `parsing::parsers` with `const for` and calls
the matching overload. Parsers never call one another as fallbacks.

`argument.names` is the declared name list with the canonical name first and
aliases after it. A named parser should match every name it accepts and always
call `ctx.record` with the canonical `argument.names[0]` so subsequent lookup
uses the canonical slot.

### `ParserResult`

| Variant | Meaning |
| --- | --- |
| `noMatch` | This parser does not claim the current token. State must be unchanged. |
| `matched` | The parser claimed the token and advanced the context. |
| `failed` | The parser claimed the token but found it invalid. |
| `help` | The token requested help. |

### `ParserContext`

Passed as `ctx: ParserContext&` to a parser.

| Field or function | Meaning |
| --- | --- |
| `ctx.session` | The active parse session. |
| `ctx.command` | Nullable pool-relative `CommandLink?` to the current command being parsed. |
| `ctx.index` | Index of the current token in `ctx.session.tokens`. |
| `ctx.optionsEnabled` | False after the core-level `--`. |
| `ctx.token()` | The current token. |
| `ctx.has(offset)` | Whether `ctx.index + offset` is in range. |
| `ctx.peek(offset)` | Token at `ctx.index + offset`. |
| `ctx.remaining()` | Tokens from `ctx.index` to the end. |
| `ctx.advance(count?)` | Advance `ctx.index`; the default is one token. |
| `ctx.record(name, text)` | Record text for the current command using the canonical argument name. |
| `ctx.fail(message)` | Record a parse error for the current command. |
| `ctx.fail(message, detail)` | Record a parse error with an appended detail. |
| `ctx.requestHelp()` | Request help for the current command. |

A parser that returns `matched` must advance past every token it claimed. A
parser that returns `failed` must not advance.

## Command construction

### `CLI<T>(name, desc?, rootArguments?)`

Creates the root command and builds its enum-based command tree. Root arguments
are parsed only while the root schema is active, before a child is selected.
Descendant commands read them through the parent context chain. The default for
`rootArguments` is `arguments([])`.

```goose
let cli .= gander::CLI<CLI>(
    "my-tool",
    "Example CLI",
    arguments([flag("verbose", "Show extra detail")]),
);
```

### `CLI(name, desc?, rootArguments?)`

Creates a root command without an enum tree. Use `command` to add subcommands.

### `command(command, name, shortdesc?, desc?, aliases?)`

Adds a subcommand to an existing command and returns it. `aliases` is an
optional `const u8[:][:]` list of extra names; `name` remains canonical and
first. Sibling command names and aliases must be unique, and command names or
aliases cannot start with `-`.

### `addCommands<T>(command, value)`

Recursively creates subcommands from a nested enum value. Used internally by
`CLI<T>` and `command<T>` when a command variant has a `commands` field.

## Command metadata

Command variants read these fields:

| Field | Type | Meaning |
| --- | --- | --- |
| `shortdesc` | `u8[:]` | Short description for help output. |
| `desc` | `u8[:]` | Long description for help output. |
| `aliases` | `const u8[:][..N]` (typical) | Extra command names; the variant name is canonical and first. |
| `arguments` | `Argument[:]` | Declarations built with `arguments([...])`. |
| `commands` | enum type | Nested subcommands. |

Variant names become canonical command names without conversion. Declare
aliases with a fixed-capacity slice so the enum field is fixed-size inside a
fixed-layout command tree:

```goose
const aliases: const u8[:][..4] = ["i", "add"],
```

Sibling command names and aliases must not collide, and command names or
aliases cannot start with `-`. Use `arguments([])` for a command with no
arguments.

## Argument declarations

### `arguments(args)`

Builds a declaration-order `Argument[:]` from `Argument` declarations. It
rejects empty names, names starting with `-`, and duplicate names within one
argument or across the list. It copies names, descriptions, defaults, and text
parser payload fields into pooled storage. Declaration order also sets
positional order.

### `positional<T>(name, desc?)`

Creates a required positional argument of type `T`.

### `positional<T>(name, value, desc?)`

Creates a positional argument whose value defaults when omitted. A text default
uses this three-argument form so it is not read as a description.

### `option<T>(name, desc?)`

Creates a required value option of type `T`.

### `option<T>(name, value, desc?)`

Creates a value option with a default. A text default uses this three-argument
form so it is not read as a description.

### `option<T>(names, desc?)`

Creates a required value option with one or more names. `names` is a name list
(`const u8[:][:]` or an array literal); the first name is canonical and the
rest are aliases.

### `option<T>(names, value, desc?)`

Creates a value option with a default and one or more names.

### `flag(name, desc?)`

Creates an optional boolean flag. It defaults to `false`.

### `flag(names, desc?)`

Creates an optional boolean flag with one or more names; the first name is
canonical and the rest are aliases.

Named arguments use bare names, not full token spellings. A one-character name
uses the short form `-x`; a longer name uses `--name`. This applies to canonical
names and aliases alike. Names cannot start with `-`, and `h` and `help` are
reserved for help. Aliases and canonical names share one namespace per command,
so every declared name on a command must be unique.

### `sentinel(name, marker, desc?)`

Creates an optional trailing argument. When `marker` appears, it and every
remaining token are captured as one value. Because the parser consumes the rest
of the token list, no subcommand can be selected after the marker.

- `sentinel` stores its marker in its `marker: const u8[:]` variant payload;
  the declaration helper populates it.
- The marker must not be empty.
- `-h` and `--help` are reserved and cannot be sentinel markers.
- `ctx.getSource(name)` distinguishes an absent capture (`default`) from a
  commandline one.
- Read the raw text with `ctx.getArg<const u8[:]>(name)` and decode it with
  `sentinelTokens(text)`, or use
  `let tokens, valid = sentinelTokens(ctx.getArg<const u8[:]>(name));`.
  Captured tokens decode directly; an absent capture decodes to an empty token
  list. Malformed stored text reports `false`.

### `Argument`

The declaration record returned by the helpers:

| Field | Type | Meaning |
| --- | --- | --- |
| `names` | `const u8[:][:]` | Declared names; the first is canonical and the rest are aliases. |
| `desc` | `const u8[:]` | Help description. |
| `kind` | `parsing::parsers` | Parser variant. |
| `defaultText` | `const u8[:]` | Rendered default text. |
| `required` | `bool` | Whether validation requires the argument. |

`positional` and `sentinel` declarations keep a single name. Help output lists
the canonical name first followed by aliases. Validation errors use the
canonical name.

### `makeRequiredArgument<T>(names, kind, desc?)`

The public constructor used by argument files for a required argument. `names`
is a name list; the first entry is canonical. Most single-name helpers pass
`[name]`. Pass a `parsing::parsers` variant value directly.

### `makeDefaultArgument<T>(names, kind, value, desc?)`

The public constructor used by argument files for an argument with a default.
`names` is a name list; the first entry is canonical. Pass a `parsing::parsers`
variant value directly.

## Exec context

`ExecContext&` is passed to the root callback and every command callback. Each
context frame describes one command in the selected chain.

| Field | Type | Meaning |
| --- | --- | --- |
| `root` | `CommandLink?` | The root command. |
| `command` | `CommandLink?` | This frame's command. |
| `helpCommand` | `CommandLink?` | Command that requested help, or `null`. |
| `errorCommand` | `CommandLink?` | Command that produced the error, or `null`. |
| `parent` | `ExecContext?` | Parent command frame, or `null` at the root. |
| `error` | `const u8[:]` | Singular parse or validation error, or `""`. |
| `helpRequested` | `bool` | Whether help was requested. |

The root callback's frame has `parent = null` and reads the root command's own
arguments with `getArg`/`getSource`. A child command reads its own arguments the
same way and reaches ancestor arguments through `ctx.parent` or
`ctx.findRoot()`. A parent option placed after a subcommand is still not parsed.
`getArg` and `getSource` look up arguments by their canonical (first) name only:
using an alias reports unknown/unset, even though the parser accepts aliases on
the command line and stores the value under the canonical name.
Command fields are nullable pool-relative `CommandLink?` values; narrow them
with a `guard`, `if`, or `assert` before dereferencing. Argument values and
sources live in runtime-owned per-invocation storage; `ExecContext` carries only
the invocation id used to locate them. Frames and shared runtime storage remain
valid while a nested invocation runs, so `ctx` and its `root`/`command` links can
still be used after a nested `run` returns.

### Argument sources

`ArgumentSource` is a closed enum:

| Variant | Meaning |
| --- | --- |
| `commandline` | The value came from the command line. |
| `default` | The argument was omitted and its declared default was used. |
| `unset` | A required argument was not supplied, or the name is unknown. |

Each context frame has source entries for every declared argument. Required
arguments that were not supplied are omitted from the value store and report
`unset`.

### Value access

| Function | Meaning |
| --- | --- |
| `ctx.getArg<T>(name)` | Read a value for this frame, converting with `validation::parse`; returns `T, bool`. |
| `ctx.getArg<T>(name, parser)` | Read a value for this frame with an explicit conversion function; returns `T, bool`. |
| `ctx.getSource(name)` | Read where this frame's argument value came from; returns `ArgumentSource`. |
| `ctx.findRoot()` | Walk parent frames to the root context; returns `ExecContext&`. |

The built-in value types are `const u8[:]`, `bool` (`true` or `false`), and
`i64`. Any other `T` is a custom type. The trailing `bool` from `getArg` is false
when the name is unknown or unset, or when the recorded text cannot be converted
to `T`; in a single-value context the first result is returned. A custom default
is stored through its text form with `validation::repr`, so define
`fn validation::repr(value: T) -> u8[>..]` when the default should parse back
predictably. Unknown names do not abort: `getArg` returns a default `T` and
`false`, and `getSource` returns `gander::ArgumentSource.unset`. Decode a sentinel
argument with `sentinelTokens(ctx.getArg<const u8[:]>(name))`.

### Validation hooks

- `validation::parse(text, _: T) -> T, bool` converts recorded text and reports
  whether it was valid. It never aborts on invalid built-in text.
- `validation::validate(text, _: T) -> bool` checks built-in text before
  callbacks run. Custom types are accepted during core validation and report
  validity through `validation::parse` when read.
- `validation::repr(value: T) -> u8[>..]` renders a default as text.

Overloads are provided for `const u8[:]`, `bool`, and `i64`. Custom types
provide their own `validation::parse` and, when defaulted, `validation::repr`.

## Lifecycle

### `defaultHandleErrors(ctx)`

An ordinary helper. If `ctx.error` is non-empty, prints the error and the
relevant command help, then calls `stop()`.

### `defaultHandleHelp(ctx)`

An ordinary helper. If `ctx.helpRequested` is true, prints the relevant command
help and calls `stop()`.

### `stop()`

Stops further command callbacks for the current invocation. Gander never calls
this implicitly. `stop()` does not abort the callback that called it; use
`shouldStop()` when later code in the same callback should be skipped. Stop
state is isolated per invocation: a nested `run` starts with a fresh stop flag,
and the caller's flag is restored when the nested invocation returns.

### `shouldStop()`

Returns whether `stop()` has been called for the current invocation.

### `exit(code)`

Ends the process with `code`. Gander never calls this implicitly.

The root callback runs after parsing and validation on every invocation,
including failures and help requests. Command callbacks run root-to-leaf only
when `stop()` has not been called.

## Running and parsing

### `run<T>(command)`

Runs the default parser with the process arguments, runs the root callback, and
dispatches command callbacks unless stopped.

### `run<T>(command, args)`

Runs the default parser with an explicit argument list. Calls are synchronous
and reentrant: a callback may call `gander::run<T>(root, args)` to dispatch a
nested invocation immediately before continuing. Pass the root command obtained
from `ctx.root` and an explicit argument list. The nested invocation parses into
its own context frames and arguments, runs with its own stop flag, and cleans up
before returning. See
[Nested invocations](building-a-cli.md#nested-invocations) for the Goose
recursion rules that apply to callbacks containing nested runs.

### `parse(command, args)`

Runs the same parser and validation without running callbacks. Returns `true`
when parsing and validation succeed, including a help request. Use it for tests
or embedding.

### `parseError()`

Returns the error text from the most recent `parse` or `run` call.

## Default handlers and output

`defaultHandleErrors` and `defaultHandleHelp` print to standard output through
`print`. Help output is currently a simple command tree. Replacing help
formatting and syntax-aware help are future work; see [PLAN.md](../PLAN.md).

## Extending the registry

An extension supplies three things for each variant:

1. a declaration helper that builds an `Argument` with that `kind`;
2. a `parsing::parser` overload for the variant;
3. documentation for the variant name and any metadata.

See [Custom parsers](custom-parsers.md) for a full example.
