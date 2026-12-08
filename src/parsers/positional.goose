/*********************** Namespace `gander` ***********************/

namespace gander;

// A required positional argument. Add `positional` to `parsing::parsers`.
fn positional<T>(
    name: const u8[:],
    desc: const u8[:] = "",
) -> Argument {
    makeRequiredArgument<T>(name, parsing::parsers.positional, ArgumentRole.positional, desc)
}

// A positional argument with a default. Add `positional` to
// `parsing::parsers`.
fn positional<T>(
    name:  const u8[:],
    value: T,
    desc:  const u8[:] = "",
) -> Argument {
    makeDefaultArgument<T>(
        name,
        parsing::parsers.positional,
        ArgumentRole.positional,
        value,
        desc,
    )
}

fn parsing::parser(
    _:        parsing::parsers.positional,
    argument: gander::Argument,
    ctx:      gander::ParserContext&,
) -> gander::ParserResult {
    ctx.record(argument.name, ctx.token());
    ctx.advance();
    gander::ParserResult.matched
}
