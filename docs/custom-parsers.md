# Custom parsers

Gander's parser registry is user-owned and compile-time. A parser is a
`parsing::parser` overload for one `parsing::parsers` variant. There is no
runtime function registry, and parsers never call one another as fallbacks; the
core owns flat dispatch.

## The three pieces

An argument file provides:

1. a declaration helper that builds an `Argument` with its parser variant;
2. a `parsing::parser` overload for that variant;
3. documentation for the variant name and metadata.

A user opts in by adding the variant to their own `parsing::parsers` enum.

## Example: a `#name value` option

Define the variant in the CLI:

```goose
enum parsing::parsers {
    flag,
    option,
    positional,
    sentinel,
    hashOption { marker: u8 = '#' },
}
```

Write the declaration helper:

```goose
fn hashOption(
    name: const u8[:],
    desc: const u8[:] = "",
) -> Argument {
    gander::makeRequiredArgument<const u8[:]>(
        name,
        parsing::parsers.hashOption { marker: '#' },
        gander::ArgumentRole.named,
        desc,
    )
}
```

`makeRequiredArgument<T>` and `makeDefaultArgument<T>` are public constructors.
The role is `ArgumentRole.named` or `ArgumentRole.positional`. The role tells
the core whether to try the parser before or after child selection and how to
render help. `meta` is an optional text field for parser metadata.

Write the parser overload:

```goose
fn parsing::parser(
    kind:     parsing::parsers.hashOption,
    argument: gander::Argument,
    ctx:      gander::ParserContext&,
) -> gander::ParserResult {
    let current = ctx.token();
    if current.len < 2 || current[0] != kind.marker {
        return gander::ParserResult.noMatch;
    }
    if current[1..] != argument.name {
        return gander::ParserResult.noMatch;
    }
    if !ctx.has(1) {
        ctx.fail("Missing value for #", argument.name);
        return gander::ParserResult.failed;
    }

    ctx.record(argument.name, ctx.peek(1));
    ctx.advance(2);
    gander::ParserResult.matched
}
```

Declare the argument and read it normally:

```goose
const arguments: Argument[:] = arguments([
    positional<const u8[:]>("target"),
    hashOption("define", "Compiler definition"),
]);

fn exec(_: CLI.build, ctx: ExecContext&) {
    print(ctx.getArg<const u8[:]>("define"));
}
```

## Parser results

| Result | Contract |
| --- | --- |
| `noMatch` | The token is not this parser's syntax. Leave the context unchanged. |
| `matched` | The parser claimed the token and advanced past every claimed token. |
| `failed` | The parser claimed the token but the token is invalid. Do not advance. |
| `help` | The token is a help request. The core records help for the current command. |

A parser that returns `noMatch` must not record a value or advance the index. A
parser that claims a token owns it: returning `failed` stops parsing with an
error instead of letting another parser reinterpret the token.

## Parser context

`ParserContext&` provides the current token and the parse session:

```goose
ctx.token()               // current token
ctx.has(1)                // is the next token present?
ctx.peek(1)               // next token
ctx.remaining()           // tokens from the current index
ctx.advance()             // consume one token
ctx.advance(2)            // consume two tokens
ctx.record(name, text)    // record a value for the current command
ctx.recordComposed(name, text) // stable storage for parser-built text
ctx.fail(message)         // record an error
ctx.fail(message, detail) // record an error with a detail
ctx.requestHelp()         // request help for the current command
```

`ctx.session` exposes the underlying token list, selected commands, and recorded
values for advanced parsers. `ctx.command` is the current command. Named
parsers run before child selection and positionals; positional parsers run after
child selection fails.

## Metadata

Fixed-size metadata can live on the variant itself:

```goose
enum parsing::parsers {
    flag,
    option,
    positional,
    sentinel,
    windowsOption { prefix: u8 = '/' },
}
```

```goose
fn windowsOption(name: const u8[:], desc: const u8[:] = "") -> Argument {
    gander::makeRequiredArgument<const u8[:]>(
        name,
        parsing::parsers.windowsOption { prefix: '/' },
        gander::ArgumentRole.named,
        desc,
    )
}
```

Text metadata belongs on `Argument.meta` instead of a variant payload. Goose
tracks slice lifetimes through the enum value, and a text payload cannot be
safely copied into pooled declaration storage. `Argument.meta` is the public,
persisted field for that metadata. The default `sentinel` uses it to store its
marker.

## Default examples

Gander's own argument files use exactly this API:

- `src/parsers/flag.goose` — `flag`
- `src/parsers/option.goose` — `option`
- `src/parsers/positional.goose` — `positional`
- `src/parsers/sentinel.goose` — `sentinel`

The sentinel is a good advanced example. It records parser-built text with
`recordComposed`, advances past the marker and the entire rest of the token
list, and therefore prevents later command selection without any core-specific
branch.

## Testing an extension

Typecheck the program and exercise both the claimed and no-match paths:

```goose
assert(gander::parse(cli, ["tool", "build", "app", "#define", "FAST=1"]));
assert(!gander::parse(cli, ["tool", "build", "app", "#define"]));
assert(gander::parseError().len > 0);
```

Use `gander::parse` when a test only needs parse success or failure, and `run`
when it also needs callback output. See `test/registry.goose` for the full
example.
