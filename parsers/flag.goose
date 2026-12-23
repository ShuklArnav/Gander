// A boolean flag. Add `flag` to the user-defined `parsing::parsers` enum.
fn flag(
    name: const u8[:],
    desc: const u8[:] = "",
) -> gander::Argument {
    gander::makeDefaultArgument<bool>(name, parsing::parsers.flag, false, desc)
}

fn parsing::parser(
    _:        parsing::parsers.flag,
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
        ctx.fail("Flag does not take a value: ", current);
        return gander::ParserResult.failed;
    }

    ctx.record(argument.name, "true");
    ctx.advance();
    gander::ParserResult.matched
}
