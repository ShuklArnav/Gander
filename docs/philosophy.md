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

**Parsing** recognizes token syntax. It turns the raw argument list into an
ordered parse result. Parsing does not need to know the declared command tree,
which arguments exist, or what type an argument has. It preserves the raw token
text and the structure the syntax exposes, such as an option name, an inline
value, a short-option cluster, a bare word, a separator, or a help request.

**Validation** resolves that ordered result against the command model. It
decides whether a bare word selects a subcommand or fills a positional, whether
an option is declared for the current command, whether a flag was given a
value, whether required arguments are present, and how recorded text converts
to the declared type.

This boundary matters because syntax and semantics change independently:

- `--port 8080` and `--verbose input.txt` have the same token shape. Only
  validation knows that `port` takes a value and `verbose` does not.
- `-abc` may be three flags or one option with the value `bc`. Only validation
  knows how the declared arguments interpret the cluster.
- `#flag` is a custom syntax, but it still resolves to an ordinary declared
  flag during validation.
- `validation::parse` is a conversion hook used during validation. It is not
  the parser stage.

Keeping parsing command-agnostic also makes parsers reusable. A parser that
recognizes Windows-style tokens can be packaged as a Goose library and combined
with Gander's defaults, because it does not need to understand the application's
command tree.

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

The intended extension model is composition:

- A parser set is a collection of token parsers with an explicit order.
- The core tries parsers in that order and stops at the first parser that
  claims the token.
- A custom parser can be placed before the defaults, so existing syntax keeps
  working while new syntax is added.
- A library can ship its own parser set. A user can combine that set with
  Gander's defaults and with application-specific parsers.
- A parser that does not claim a token returns a no-match result; the core
  continues. A parser that claims a token but finds it invalid returns an error,
  so the token is not silently reinterpreted by a later parser.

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
- a syntax parser that does not consult the command tree;
- validation that owns command and argument resolution;
- defaults that can be omitted, replaced, or reordered;
- documentation that explains both the default and the extension point.

Avoid:

- runtime function registries (Goose does not support them);
- parser chains that grow the stack;
- parsers that silently swallow invalid tokens;
- help output that assumes one syntax;
- extension points that only work by forking Gander.

The current implementation is mid-migration. The whole-argv custom parser API is
provisional and will be replaced by a token-oriented parser registry. See
[REPOSITORY_DIRECTION.md](../REPOSITORY_DIRECTION.md) for the concrete next
steps.
