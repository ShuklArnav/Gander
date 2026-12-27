// A required value option. Add `option` to `parsing::parsers`.
fn option<T>(
    name: const u8[:],
    desc: const u8[:] = "",
) -> gander::Argument {
    gander::validateNamedArgumentNames([name]);
    gander::makeRequiredArgument<T>(
        [name],
        parsing::parsers.option,
        desc,
    )
}

// A value option with a default. Add `option` to `parsing::parsers`.
fn option<T>(
    name:  const u8[:],
    value: T,
    desc:  const u8[:] = "",
) -> gander::Argument {
    gander::validateNamedArgumentNames([name]);
    gander::makeDefaultArgument<T>(
        [name],
        parsing::parsers.option,
        value,
        desc,
    )
}

// A required value option with one or more names. The generic `names`
// parameter keeps an inline name list distinct from the defaulted overload
// below when `T` is `const u8[:]`.
fn option<T, NS>(
    names: NS,
    desc:  const u8[:] = "",
) -> gander::Argument {
    gander::validateNamedArgumentNames(names);
    gander::makeRequiredArgument<T>(
        names,
        parsing::parsers.option,
        desc,
    )
}

// A required value option with one or more names already held in a slice.
fn option<T>(
    names: const u8[:][:],
    desc:  const u8[:] = "",
) -> gander::Argument {
    gander::validateNamedArgumentNames(names);
    gander::makeRequiredArgument<T>(
        names,
        parsing::parsers.option,
        desc,
    )
}

// A value option with a default and one or more names.
fn option<T>(
    names: const u8[:][:],
    value: T,
    desc:  const u8[:] = "",
) -> gander::Argument {
    gander::validateNamedArgumentNames(names);
    gander::makeDefaultArgument<T>(
        names,
        parsing::parsers.option,
        value,
        desc,
    )
}

fn parsing::parser(
    _:        parsing::parsers.option,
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
        ctx.record(argument.names[0], current[equals + 1..]);
        ctx.advance();
        return gander::ParserResult.matched;
    }

    if !ctx.has(1) {
        ctx.fail("Missing value for option: ", namePart);
        return gander::ParserResult.failed;
    }

    ctx.record(argument.names[0], ctx.peek(1));
    ctx.advance(2);
    gander::ParserResult.matched
}
