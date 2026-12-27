// A boolean flag. Add `flag` to the user-defined `parsing::parsers` enum.
fn flag(
    name: const u8[:],
    desc: const u8[:] = "",
) -> gander::Argument {
    flag([name], desc)
}

// A boolean flag with one or more names. The first name is canonical, and
// one-character names use the short `-x` form.
fn flag(
    names: const u8[:][:],
    desc:  const u8[:] = "",
) -> gander::Argument {
    gander::validateNamedArgumentNames(names);
    gander::makeDefaultArgument<bool>(names, parsing::parsers.flag, false, desc)
}

fn parsing::parser(
    _:        parsing::parsers.flag,
    argument: gander::Argument,
    ctx:      gander::ParserContext&,
) -> gander::ParserResult {
    let current = ctx.token();
    let namePart = gander::tokenNameBeforeEquals(current);
    if !gander::namesMatchTokenName(argument.names, namePart) {
        return gander::ParserResult.noMatch;
    }

    let equals = current.position('=');
    if equals >= 0 {
        ctx.fail("Flag does not take a value: ", current);
        return gander::ParserResult.failed;
    }

    ctx.record(argument.names[0], "true");
    ctx.advance();
    gander::ParserResult.matched
}
