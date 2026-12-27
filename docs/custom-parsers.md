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
`import gander.defaults;` provides a default enum containing Gander's built-in
variants. Because `defaults.goose` declares that enum, a program that adds
custom variants instead imports the individual `gander.parsers.*` files it
needs plus `gander.validators`, and defines its own `parsing::parsers` enum.

## Example: a `#name value` option

Define the variant and add the parser files its other variants need:

```goose
import gander.parsers.flag;
import gander.parsers.option;
import gander.parsers.positional;
import gander.parsers.sentinel;
import gander.validators;

enum parsing::parsers {
    flag,
    option,
    positional,
    sentinel { marker: const u8[:] },
    hashOption { marker: u8 = '#' },
}
```

Write the declaration helper:

```goose
fn hashOption(
    names: const u8[:][:],
    desc:  const u8[:] = "",
) -> Argument {
    return gander::makeRequiredArgument<const u8[:]>(
        names,
        parsing::parsers.hashOption { marker: '#' },
        desc,
    );
}
```

The declaration helper constructs the parser variant value directly and passes
it to `makeRequiredArgument<T>` or `makeDefaultArgument<T>`, including explicit
payload fields such as `hashOption { marker: '#' }`. Both constructors are
public and take an `argument.names` list with the canonical name first. A
single-name helper passes `[name]`; a helper that supports aliases can accept a
name list and pass it straight through. A custom helper is responsible for any
name validation its syntax needs. The parser variant decides whether the core
treats an argument as positional or named: `parsing::parsers.positional` is
positional, all other variants are named. The validation category is derived
from `T` when the helper is expanded.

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
    if !gander::hasName(argument.names, current[1..]) {
        return gander::ParserResult.noMatch;
    }
    if !ctx.has(1) {
        ctx.fail("Missing value for #", argument.names[0]);
        return gander::ParserResult.failed;
    }

    ctx.record(argument.names[0], ctx.peek(1));
    ctx.advance(2);
    gander::ParserResult.matched
}
```

The parser checks every name in `argument.names`, so an alias such as `def`
works the same as the canonical `define` name. It records the value under
`argument.names[0]` so handlers always read the canonical name.

Declare the argument and read it normally:

```goose
const arguments: Argument[:] = arguments([
    positional<const u8[:]>("target"),
    hashOption(["define", "def"], "Compiler definition"),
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
ctx.record(name, text)    // record a value under the canonical argument name
ctx.fail(message)         // record an error
ctx.fail(message, detail) // record an error with a detail
ctx.requestHelp()         // request help for the current command
```

A parser that builds new text should append its bytes to `ctx.session.text`
and record the resulting slice. The session text is grow-only, so views into it
stay valid after the parser returns; the `sentinel` file uses this for captured
token lists.

`ctx.session` exposes the underlying token list, selected commands, and recorded
values for advanced parsers. `ctx.command` is a nullable pool-relative
`CommandLink?` to the current command. Named parsers run before child selection
and positionals; positional parsers run after child selection fails.

## Metadata

Metadata can live on the variant itself. A custom parser set still imports the
individual parser files it uses and defines its own enum:

```goose
enum parsing::parsers {
    flag,
    option,
    positional,
    sentinel { marker: const u8[:] },
    windowsOption { prefix: u8 = '/' },
}
```

```goose
fn windowsOption(name: const u8[:], desc: const u8[:] = "") -> Argument {
    return gander::makeRequiredArgument<const u8[:]>(
        [name],
        parsing::parsers.windowsOption { prefix: '/' },
        desc,
    );
}
```

`Argument` has no separate metadata field. Metadata can live on a variant
payload as above. `arguments()` persists `const u8[:]` payload fields into pooled
declaration storage, so text metadata can live in the payload too. The default
`sentinel` stores its marker in its `marker: const u8[:]` variant payload. Its
declaration helper expands `parsing::parsers` directly to construct the payload,
and `sentinelTokens` decodes recorded text: the marker-less default decodes to an
empty token list and captured values decode as their length-prefixed tokens.
`Argument` has one required metadata field, `names`; declaration helpers that
only support one name wrap it as `[name]`.

## Default examples

Gander's own argument files use exactly this API:

- `parsers/flag.goose` - `flag`
- `parsers/option.goose` - `option`
- `parsers/positional.goose` - `positional`
- `parsers/sentinel.goose` - `sentinel`

`defaults.goose` imports those four files and `validators.goose` and defines
the default `parsing::parsers` enum, so a program using only Gander's defaults
can write `import gander.defaults;`. A program with custom parser variants
imports the individual files it uses and defines its own enum instead.

The sentinel is a good advanced example. It reads its marker from its variant
payload, appends a tagged, length-prefixed encoding of the remaining tokens to
`ctx.session.text`, records that slice, and advances past the marker and the
entire rest of the token list. Read the raw value and decode it with
`sentinelTokens`; the function returns the captured tokens and a validity flag.
Because no tokens remain, no later command can be selected without any
core-specific branch.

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
