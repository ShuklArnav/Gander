# Contributing to Gander

Contributions are welcome. Keep changes focused and follow the
existing Goose idioms used throughout the repository.

## Development setup

Gander is a small CLI library for the [Goose](https://github.com/aardappel/goose)
programming language. It builds a command tree from Goose enums and dispatches
matching `exec` overloads for the root command and selected subcommands.
Gander supports Goose v2026.4 (runtime dce889723a23) or later.

## Checks

Typecheck, build, format, and run the integration examples with one command:

```powershell
python scripts/runTests.py
```

That script formats Goose sources, typechecks every `test/*.goose` file and the
sample, builds them with debug checks, and runs each executable. For focused
work, you can still run a single example directly:

```powershell
goose check test/test.goose
goose test/test.goose
```

When changing command construction, parsing, conversion, validation, or
dispatch, run `scripts/runTests.py`. Keep the examples' output comments
accurate.

To format changed Goose files:

```powershell
goose format test/test.goose
goose format .
```

## Code conventions

- Public API names belong in the `gander` namespace.
- Enum variant types used by callers remain in the caller's import scope.
- Preserve relative references and pool ownership for `Command` and `Argument` storage.
- Use `const for` and `const if` for compile-time enum and field specialization.
- Use `recursive fn` for recursion or nested enum specialization.
- Follow Goose statement-ending rules; block constructs do not need trailing semicolons.
- Use `const u8[:]` for immutable strings and `u8[>..]` for assembled output buffers.

## Pull requests

Before opening a pull request:

1. Describe the user-visible behavior and implementation changes.
2. Add or update the focused example if dispatch or command construction changes.
3. Run the checks above.
4. Call out syntax or API changes clearly.
5. Format modified Goose files using `goose format`.

Do not include build artifacts or unrelated formatting changes.