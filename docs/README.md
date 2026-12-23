# Gander documentation

Gander builds command-line interfaces from Goose enums. It discovers commands,
options, and positional arguments from enum variants, then dispatches matching
`exec` overloads.

Gander is an extremely thin wrapper with out-of-the-box-like defaults. Parsing
and validation are separate stages, and every extension point is public: users
can compose parsers, argument declarations, validation, help, and dispatch to
build their own CLI conventions. See [Philosophy](philosophy.md) for the
principles behind that design.

Most programs can start with `import gander.defaults;`, which supplies the
default `parsing::parsers` enum, the built-in argument files, and value
conversions. Programs that add custom parser variants import the individual
`gander.parsers.*` files and define their own enum.

> **Note:** Gander's API is unstable until v2.0.0. Breaking changes may land in
> any release before then.

## Guides

- [Philosophy](philosophy.md)
- [Building a CLI](building-a-cli.md)
- [Argument parsing](argument-parsing.md)
- [Custom parsers](custom-parsers.md)
- [API reference](api-reference.md)
- [Migrating from v1](migration.md)
- [Repository direction](../REPOSITORY_DIRECTION.md)
- [Implementation plan](../PLAN.md)
