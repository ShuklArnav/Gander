# Philosophy

Gander is an extremely thin wrapper with out-of-the-box-like defaults.

That sentence is the design constraint behind every API in the project. Gander
should make a normal command-line interface pleasant to build without turning
the library into a framework that hides or restricts the machinery underneath.

## Thin wrapper

Gander does not invent a separate configuration language for command-line
interfaces. Commands, argument declarations, parsing, validation, help, and
dispatch are ordinary Goose types and functions.

A thin wrapper means:

- The built-in behaviour is implemented with the same public building blocks
  users have access to.
- A user can wrap a helper such as `option`, `flag`, or `positional` to add
  their own convention without rewriting the command model.
- A user can replace a stage instead of working around it. If the default
  parser does not fit, the parser can be replaced or composed with another
  parser set.
- There is no hidden fallback that users cannot inspect or override.

The goal is not to remove abstraction. The goal is to make every abstraction
visible and composable.

## Out-of-the-box-like defaults

A new Gander program should feel complete without a long configuration phase.
The default command tree, argument declarations, Unix/GNU-style parsing,
validation, help output, and `exec` dispatch should be enough to build a normal
CLI.

Defaults are conventions, not constraints:

- The default parser is a starting point, not the only parser.
- The default argument helpers are ordinary functions, not privileged
  constructors.
- The default validation and help output are replaceable stages, not fixed
  behaviour.
- A user who wants Windows-style `/flag` syntax, GCC-style `-Dkey=value`, or a
  custom `#flag` should be able to add it without reimplementing the parts that
  already work.

"Out-of-the-box-like" is deliberate. Gander should feel as if it came with the
conventions a CLI author expects, while remaining a library that can be taken
apart.

## Parsing and validation are separate

Parsing and validation answer different questions.

**Parsing** is the single-pass token loop. The core walks the argument list once
and keeps the active command schema. For each token it asks the declared parser
for the current command's arguments to claim the token, selects a child command
when allowed, fills positionals, or records an error. A parser receives the
declared `Argument` and a `ParserContext`; it recognizes token syntax such as
`--name`, `--name=value`, a bare word, or a trailing marker. It preserves the
raw token text and reports a result.

**Validation** checks required arguments and built-in value text, applies
defaults, and exposes recorded text through `getArg<T>`. `validation::validate`
checks built-in value text before callbacks run. `validation::parse` converts
text to the declared type when a handler reads a value and returns `T, bool`
rather than aborting on invalid input. Neither is the parser stage.

This boundary matters because syntax and semantics change independently:

- `--port 8080` and `--verbose input.txt` have the same token shape. The
  declared parser for each argument decides how the token is consumed.
- `-abc` may be three flags or one option with the value `bc`. The declared
  parser variants decide how the token is interpreted.
- `#flag` is a custom syntax, but it still resolves to an ordinary declared
  argument through its own parser variant.
- `validation::parse` is a conversion hook. It never decides which token belongs
  to which argument, and its trailing `bool` reports conversion validity without
  aborting.
- `validation::validate` mirrors `validation::parse` for validation-only checks
  and never decides token ownership either.

The command-aware core makes root arguments work naturally: the root schema is
active until a child is selected, so `--config prod serve` parses `--config` as a
root option while `serve --config prod` reports an unknown option for the child.
Descendant callbacks reach root values through the parent context chain. Parsers
remain reusable because a custom parser only needs to understand one argument's
token syntax; the core owns command selection and ordering.

## Everything is public

Gander is open source, so there is no reason to pretend that some parts are
internal and others are external. Users should be able to customize any
behaviour they can observe.

That means:

- Public helpers are real extension points, not wrappers around a private API.
- Types such as commands, argument declarations, parse results, and validation
  results are part of the documented surface.
- Users can define their own argument helpers, parser sets, validation rules,
  and help formatting.
- A library can build on Gander and expose another layer of conventions without
  forking the core.

The cost is that public contracts must be documented and versioned carefully.
Before v2.0.0 the API is explicitly unstable. After that, changes to public
types and functions are breaking changes.

## Composition over a fixed grammar

Gander should not hard-code one CLI grammar. Unix/GNU conventions are the
default, not the definition of a CLI.

The extension model is composition:

- A parser set is a `parsing::parsers` enum, supplied by a preset such as
  `gander.defaults` or declared by the program.
- Each variant carries one token syntax, such as a flag, a value option, a
  positional, or a trailing capture.
- The core expands the enum and calls the matching `parsing::parser` overload
  for each declared argument. Dispatch is flat; parsers do not call one another.
- A custom parser set can import the default argument files alongside a custom
  variant, so existing syntax keeps working while new syntax is added.
- A library can supply a complete preset or a single argument file. A user opts
  into a variant by adding it to their own enum, or imports `gander.defaults`
  when the built-in set is enough.
- A parser that does not claim a token returns `ParserResult.noMatch`; the core
  continues. A parser that claims a token but finds it invalid returns
  `ParserResult.failed`, so the token is not silently reinterpreted by a later
  parser.

The parser registry is a compile-time construct. Goose function values cannot be
stored in runtime data, so parser sets are expressed with enums, overloads, and
compile-time expansion rather than a mutable runtime registry. The core calls
parsers flat; parsers do not call one another as fallbacks, which avoids stack
growth.

## A library, not a tool

Gander is not a finished CLI. It is a library for building CLIs and for building
libraries that build CLIs.

That distinction drives the API:

- There is no fixed "Gander way" to spell every option.
- There is no privileged parser that users cannot replace.
- There is no hidden command model that extensions cannot reach.
- Defaults are provided because they are useful, not because they are required.

A good Gander extension should feel like a first-class part of the library. A
Windows-style parser library, a response-file parser, or a custom argument
declaration library should be able to compose with Gander and with each other.

## What this means in practice

When adding or changing an API, prefer:

- a public helper over a hidden special case;
- a composable stage over a monolithic function;
- an explicit parse result over mutable global state;
- a parser that receives only the argument and token context it needs;
- explicit error, help, stop, and exit handling;
- defaults that can be omitted, replaced, or reordered;
- documentation that explains both the default and the extension point.

Avoid:

- runtime function registries (Goose does not support them);
- parser chains that grow the stack;
- parsers that silently swallow invalid tokens;
- hidden printing, stopping, or process exit;
- help output that assumes one syntax;
- extension points that only work by forking Gander.

The redesign described in [REPOSITORY_DIRECTION.md](../REPOSITORY_DIRECTION.md)
has landed in the source tree. Help rendering refinements and optional strict
grammar modes remain future work; see [PLAN.md](../PLAN.md).
