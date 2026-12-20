// A required value option. Add `option` to `parsing::parsers`.
fn option<T>(
    name: const u8[:],
    desc: const u8[:] = "",
) -> gander::Argument {
    gander::makeRequiredArgument<T>(name, parsing::parsers.option, desc)
}

// A value option with a default. Add `option` to `parsing::parsers`.
fn option<T>(
    name:  const u8[:],
    value: T,
    desc:  const u8[:] = "",
) -> gander::Argument {
    gander::makeDefaultArgument<T>(name, parsing::parsers.option, value, desc)
}

fn parsing::parser(
    _:        parsing::parsers.option,
    argument: gander::Argument,
    ctx:      gander::ParserContext&,
) -> gander::ParserResult {
    let current = ctx.token();
    if current.len < 3 { return gander::ParserResult.noMatch; }
    if current[..2] != "--" {
        return gander::ParserResult.noMatch;
    }

    const equals = current.position('=');
    const name = if equals >= 0 {
        current[2..equals]
    } else {
        current[2..]
    };

    if name != argument.name { return gander::ParserResult.noMatch; }

    if equals >= 0 {
        ctx.record(argument.name, current[equals + 1..]);
        ctx.advance();
        return gander::ParserResult.matched;
    }

    if !ctx.has(1) {
        ctx.fail("Missing value for option: --", argument.name);
        return gander::ParserResult.failed;
    }

    ctx.record(argument.name, ctx.peek(1));
    ctx.advance(2);
    gander::ParserResult.matched
}
