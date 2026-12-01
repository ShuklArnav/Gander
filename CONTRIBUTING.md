# Contributing to Gander

Contributions are welcome. Keep changes focused and follow the
existing Goose idioms used throughout the repository.

## Development setup

Gander is a small CLI library for the [Goose](https://github.com/aardappel/goose)
programming language. It builds a command tree from Goose enums and dispatches
matching `exec` overloads for the root command and selected subcommands.

Gander targets the upstream Goose compiler. It uses only the two-binding
`fields<T>` expansion form:

```goose
const for <NAME, ACCESSOR> in fields<MyStruct> {}
```

The accessor binding can be used in member position, such as `value.ACCESSOR`.
Do not introduce a third read-type binding. When a nested enum type is needed,
pass a field value to a generic helper so the compiler infers the type from the
value instead.

## Checks

Typecheck and run the integration example:

```powershell
goose check test/test.goose
goose test/test.goose
```

For overflow, range, and tag checks, use:

```powershell
goose test/test.goose --debug
```

When changing command construction, parsing, validation, or dispatch, run both
typechecking and execution for `test/test.goose` and `test/parse.goose`. Keep
the examples' output comments accurate.

To format changed Goose files:

```powershell
goose format test/test.goose
goose format src/model.goose
goose format src/arguments.goose
goose format src/commands.goose
goose format src/parser.goose
goose format src/help.goose
goose format src/run.goose
goose format src/init.goose
goose format gander.goose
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

Do not include build artifacts or unrelated formatting changes.
