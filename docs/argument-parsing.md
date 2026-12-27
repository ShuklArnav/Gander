# Argument parsing

Gander separates parsing from validation:

- **Parsing** is the single-pass token loop. It recognizes token syntax, keeps
  the current command schema active, selects subcommands, and records raw text.
- **Validation** checks required arguments, applies defaults, and checks
  built-in value text with `validation::validate`. `validation::parse` converts
  recorded text when a handler reads a value and returns `T, bool`.

`validation::parse` and `validation::validate` are not the parser stage.

## The single pass

Gander walks the argument list once. The first token, the executable name, is
skipped. For every later token:

1. If options are enabled and the token is `--`, disable options and continue.
2. If options are enabled and the token is `-h` or `--help`, request help.
3. Try the current command's named parsers in declaration order. Each parser
   matches every declared name, including aliases.
4. If nothing claims a token that begins with `-`, record an unknown-option
   error.
5. If the token matches a child command's canonical name or alias and selection
   is allowed, select that child command.
6. Fill the next positional with its parser.
7. Otherwise, record an error.

Command selection is allowed only when the current command has no required
positional arguments left. That preserves the rule that a matching child name
(or alias) wins over an optional positional but not over a required one.

After a child is selected, only the child's schema parses later tokens. Root
arguments are no longer parsed, so a root option placed after a subcommand is
reported as unknown to the child. Root values remain readable through the
parent context chain (`ctx.parent` or `ctx.findRoot()`).

## Root and ancestor arguments

Declare root arguments through `CLI<T>`:

```goose
let cli .= gander::CLI<CLI>(
    "tool",
    "Example CLI",
    arguments([option<const u8[:]>("profile", "dev", "Root profile")]),
);
```

```goose
cli.run<CLI>(["tool", "--profile", "prod", "serve", "input.txt"]);
```

`--profile` is parsed while the root schema is active. Inside `serve`,
`ctx.parent.getArg<const u8[:]>("profile")` returns `"prod"` when `serve` is a
direct child of the root. Deeper commands walk `parent` or call
`ctx.findRoot()`.

Root positionals work the same way. A required root positional must be filled
before a child can be selected; an optional root positional yields to a matching
child name.

## `--` and help

- `--` disables named parsing and child selection. Later tokens are positionals.
- `-h` and `--help` request help for the current command. Named arguments cannot
  declare `h` or `help` as a name or alias.
- A help request skips validation. The root callback runs with
  `ctx.helpRequested == true`; `defaultHandleHelp` prints help and stops command
  callbacks.
- Named parsers are not tried after `--`, so a sentinel marker after `--` is
  ordinary positional input.

## Sentinel arguments

A sentinel captures a trailing list of tokens:

```goose
arguments([
    positional<const u8[:]>("program"),
    sentinel("args", "--@", "Trailing program arguments"),
])
```

```goose
cli.run<CLI>(["tool", "run", "python", "--@", "-c", "print(1)"]);
```

Inside the `run` callback:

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

The sentinel parser consumes the marker and every remaining token. Because no
tokens remain, no child command can be selected after the marker. The capture is
optional; an absent marker reports `gander::ArgumentSource.default` and uses
empty default text, which `sentinelTokens` decodes to an empty token list. The
marker must be non-empty and cannot be `-h` or `--help`. Declare the sentinel
variant with its marker payload: `sentinel { marker: const u8[:] }`.
Import `gander.defaults` for the default parser set, or import the individual
`gander.parsers.*` files and define a custom `parsing::parsers` enum.

## Argument forms

- `--verbose` sets a flag; `-v` also sets `verbose` when declared with alias `v`.
- `--port 8080` sets a value option from the next token.
- `--port=8080` sets a value option from the same token.
- Short names and aliases use the same forms: `-p 8080`, `-p=8080`, and any
  long alias with either a following value or `=value`.
- `--` ends named parsing; remaining tokens are handled as positionals.
- `-h` or `--help` requests help for the current command.

Positionals are supplied in declaration order. Options and positionals can be
interleaved while options are enabled. A value option consumes the next token
even when it looks like an option.

## Names and aliases

Named arguments, commands, and aliases use bare identifier names, not full token
spellings. A one-character argument name maps to the short form `-x`; a longer
name maps to `--name`. The same rule applies to every name in an argument's
name list, so `flag(["all", "a"])` matches `--all` and `-a`.

The first name in an argument's `names` list is canonical. The parser recognizes
all names and stores a matched value under the canonical name, so handlers read
and check sources using the canonical name only. Looking up an alias with
`getArg` or `getSource` reports unknown/unset. Parsed values, validation errors,
and the first entry of help output use the canonical name; help then lists the
aliases. Command variant names are canonical too; extra command aliases match
the same subcommand and run the same callback.

Validation rejects empty names, names or aliases starting with `-`, duplicate
names within an argument, duplicate names across a command's arguments, sibling
command name or alias collisions, and the reserved flag/option names `h` and
`help`. Command aliases are listed in an enum variant's `aliases` field, for
example `const aliases: const u8[:][..4] = ["s", "srv"]`.

## Declaring arguments

```goose
enum CLI {
    serve {
        const arguments: Argument[:] = arguments([
            positional<const u8[:]>("input"),
            option<i64>(["port", "p"], "Listening port"),
            flag(["verbose", "v"]),
        ]),
    },
}

fn exec(_: CLI.serve, ctx: ExecContext&) {
    print(ctx.getArg<const u8[:]>("input"), " ",
        ctx.getArg<i64>("port"), " ",
        ctx.getArg<bool>("verbose"));
}
```

Use `positional<T>(name, desc?)` for a required positional and the
`positional<T>(name, value, desc?)` overload for a positional with a default.
Use `option<T>(name, desc?)` for a required value option and the
`option<T>(name, value, desc?)` overload for a value option with a default.
`option` also accepts a name list instead of a single name, for both required
options and options with defaults. `flag(name, desc?)` declares a boolean flag
that defaults to `false`; `flag(names, desc?)` accepts a name list. Positionals
and sentinels keep one name. A text default uses the three-argument form so it
is not read as a description.

The built-in value types are `const u8[:]`, `bool`, and `i64`. Boolean options
accept `true` or `false`. `ctx.getSource(name)` reports whether a value came from
the command line or a default, including when a value has a default. Unknown
names do not abort: `getArg` returns a default `T` and `false`, and `getSource`
returns `gander::ArgumentSource.unset`. `getArg` returns `T, bool`, where the trailing
`bool` is false when the name is unknown or unset, or when stored text cannot be
converted; in a single-value context the first result is returned. Built-in text
is checked before callbacks by `validation::validate`; custom types report
validity through `validation::parse`. A value option or positional without a
default is required. Commands with no arguments use `arguments([])`.

## Custom argument types

Declare a custom positional or option with the same helpers and read it with
`getArg<T>`. A `validation::parse` overload is used by the two-argument form and
returns `T, bool`:

```goose
import std;

struct Endpoint { host: const u8[:], port: i64 }

fn validation::parse(text: const u8[:], _: Endpoint) -> Endpoint, bool {
    let parts = split(text, ':');
    if parts.len != 2 { return Endpoint { text, 0 }, false; }
    let port, ok = parse_int(parts[1]);
    if !ok { return Endpoint { text, 0 }, false; }
    return Endpoint { parts[0], port }, true;
}

enum CLI {
    connect {
        const arguments: Argument[:] = arguments([
            positional<Endpoint>("endpoint", "HOST:PORT"),
        ]),
    },
}

fn exec(_: CLI.connect, ctx: ExecContext&) {
    let endpoint = ctx.getArg<Endpoint>("endpoint");
    print(endpoint.host, ":", endpoint.port);
}
```

Use `ctx.getArg<Endpoint>("endpoint", parseEndpoint)` when the conversion
function has another name or lives in a namespace; its signature is also
`fn(const u8[:], T) -> T, bool`. Custom values are recorded as text and
converted when the handler reads them. Custom parsers can inspect
`argument.names` to accept multiple names, but must record values with the
canonical `argument.names[0]`. A custom `validation::validate(text, _: T)
-> bool` overload can provide a separate validity check. A custom default is
stored through its text form with `repr`, so define
`fn validation::repr(value: T) -> u8[>..]` when the default should parse back
predictably.

## Errors and lifecycle

Unknown options, flags with values, missing required values, invalid built-in
typed values, and extra positionals produce one singular error. Conversion
failures for custom types are reported by the trailing `bool` of `getArg`.
Gander does not print errors automatically. The root callback runs after parsing
with the error in `ctx.error`; call `gander::defaultHandleErrors(ctx)` to print
it and stop command callbacks, or handle it yourself.

After a successful parse and validation, Gander calls each selected command in
root-to-leaf order. The root callback runs first on every invocation, including
help and parse failures. A selected group callback runs even when no child is
selected. Command callbacks are skipped only when `gander::stop()` has been
called.
