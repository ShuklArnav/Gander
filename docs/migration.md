# Migrating from v1

Gander v2 replaces the whole-argv custom parser API with a user-defined parser
registry, replaces `ArgumentValues` with an `ExecContext`, and moves the root
callback after parsing. This page lists the breaking changes and how to express
the same program with the v2 API.

v1.0.1 is the last release with the old API. The v2 API is unstable until v2.0.0
is released.

## Define a parser registry

Every program that imports Gander either uses the default parser set or defines
its own `parsing::parsers` enum. A CLI that uses only Gander's defaults writes:

```goose
import gander.defaults;
```

This imports the default argument files and `validators.goose` and defines the
default parser enum containing `flag`, `option`, `positional`, and `sentinel`.
A program that adds extension variants defines its own `parsing::parsers` enum
instead, importing the individual parser files it uses and
`gander.validators`. There is no runtime registry.

## Replace `ArgumentKind` with a parser variant

v1 declared arguments with an `ArgumentKind`:

```goose
// v1
positional<const u8[:]>("directory"),
flag("verbose"),
```

The declaration helpers keep their names, but `Argument.kind` is now a
`parsing::parsers` variant. A custom argument file supplies a declaration helper
that constructs its variant value directly and passes it to
`makeRequiredArgument` or `makeDefaultArgument`:

```goose
// v2
fn hashOption(name: const u8[:], desc: const u8[:] = "") -> Argument {
    return gander::makeRequiredArgument<const u8[:]>(
        [name],
        parsing::parsers.hashOption { marker: '#' },
        desc,
    );
}
```

The variant decides whether the core treats an argument as positional or named:
`parsing::parsers.positional` is positional, all other variants are named.

`Argument.name` is now `Argument.names`, a list with the canonical name first
and any aliases after it. Pass a name list to `makeRequiredArgument` and
`makeDefaultArgument`; a single-name helper passes `[name]`. A parser must match
every entry in `argument.names` and record values under the canonical
`argument.names[0]`. Handlers continue to read and check sources by the canonical
name.

Command aliases are declared per variant with an `aliases` field, for example
`const aliases: const u8[:][..4] = ["s", "srv"]`. The variant name remains
canonical.

## Replace the whole-argv custom parser

The v1 `run` overload accepted a compile-time function:

```goose
// v1
fn customParser(command: gander::Command&, args: u8[:][:]) -> bool {
    gander::parse(command, args)
}

cli.run<CLI>(customParser);
```

That overload is removed. A custom syntax is now one argument file with a
`parsing::parser` overload:

```goose
// v2
fn parsing::parser(
    _:        parsing::parsers.hashOption,
    argument: gander::Argument,
    ctx:      gander::ParserContext&,
) -> gander::ParserResult {
    // Recognize the token, call ctx.record and ctx.advance, then return
    // ParserResult.matched. Return ParserResult.noMatch without mutating.
    gander::ParserResult.noMatch
}
```

The core owns flat dispatch over `parsing::parsers`; parsers do not call one
another. `recordCommand`, `recordOption`, `recordFlag`, `recordPositional`, and
`setParseError` from v1 are replaced by `ctx.record`, `ctx.fail`, and
`ctx.requestHelp`. A parser that builds new text appends it to
`ctx.session.text` before recording the slice.

## Replace `ArgumentValues` with `ExecContext`

Handlers no longer receive a name-keyed dictionary:

```goose
// v1
fn exec(_: CLI.serve, values: ArgumentValues) {
    print(gander::get<const u8[:]>(values, "directory"));
    if gander::isProvided(values, "directory") {
        print(" supplied");
    }
}
```

They receive an `ExecContext&`:

```goose
// v2
fn exec(_: CLI.serve, ctx: ExecContext&) {
    print(ctx.getArg<const u8[:]>("directory"));
    if ctx.getSource("directory") == gander::ArgumentSource.commandline {
        print(" supplied");
    }
}
```

The mapping is:

| v1 | v2 |
| --- | --- |
| `gander::get<T>(values, name)` | `ctx.getArg<T>(name)` |
| `gander::get<T>(values, name, parser)` | `ctx.getArg<T>(name, parser)` |
| `gander::isProvided(values, name)` | `ctx.getSource(name) == gander::ArgumentSource.commandline` |
| `ArgumentValues` | `ExecContext&` |

Root arguments are declared through the third parameter of `CLI<T>`. Child
commands read them through the parent context chain:

```goose
let cli .= gander::CLI<CLI>(
    "my-tool",
    "Example CLI",
    arguments([option<const u8[:]>("profile", "dev", "Profile name")]),
);
```

Inside a direct child of the root, `ctx.parent.getArg<const u8[:]>("profile")`
reads the root value. Deeper commands walk `parent` or call `ctx.findRoot()`.

## Move custom conversion into `validation`

v1 used a global `fn parse(const u8[:]) -> T` for a custom type. v2 uses the
`validation` namespace and passes a type tag:

```goose
// v2
fn validation::parse(text: const u8[:], _: Endpoint) -> Endpoint, bool {
    // Return the converted value and whether the text was valid.
}
```

`validation::validate(text, _: T) -> bool` provides the same overload shape for
validation-only checks. `validation::parse` never aborts on invalid input and
reports validity through its trailing `bool`; `getArg` returns `T, bool`.
`validation::repr` renders a custom default back to text. Use the explicit
`ctx.getArg<T>(name, conversion)` form when the conversion function has another
name; its signature is also `fn(const u8[:], T) -> T, bool`.

## Root callback timing and lifecycle

The v1 root callback had the form `fn exec(args)` and ran before parsing. The v2
root callback has the form `fn exec(ctx: ExecContext&)` and runs after parsing
and validation on every invocation, including failures and help requests.

v1 printed errors and help automatically after the root callback. v2 does not
print, stop, or exit on its own. Call the default handlers from the root
callback:

```goose
fn exec(ctx: ExecContext&) {
    gander::defaultHandleErrors(ctx);
    gander::defaultHandleHelp(ctx);
}
```

`defaultHandleErrors` and `defaultHandleHelp` are ordinary helpers. A custom
handler can inspect `ctx.error` or `ctx.helpRequested` and call `gander::stop()`
or `gander::exit(code)` itself.

## Remove custom parser state helpers

If a v1 custom parser only wrapped the default parser, delete it and call
`gander::parse` or `run` directly. If it added a token syntax, split it into
declaration helper, parser overload, and documentation, as described in
[Custom parsers](custom-parsers.md).
