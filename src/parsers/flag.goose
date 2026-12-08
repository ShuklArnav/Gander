/*********************** Namespace `gander` ***********************/

namespace gander;

// A boolean flag. Add `flag` to the user-defined `parsing::parsers` enum.
fn flag(
    name: const u8[:],
    desc: const u8[:] = "",
) -> Argument {
    makeDefaultArgument<bool>(name, parsing::parsers.flag, ArgumentRole.named, false, desc)
}

fn parsing::parser(
    _:        parsing::parsers.flag,
    argument: gander::Argument,
    ctx:      gander::ParserContext&,
) -> gander::ParserResult {
    let current = ctx.token();
    if current.len < 3 { return gander::ParserResult.noMatch; }
    if current[0] != '-' || current[1] != '-' {
        return gander::ParserResult.noMatch;
    }

    var equals = -1;
    var index = 2;
    while index < current.len {
        if current[index] == '=' {
            equals = index;
            break;
        }
        index += 1;
    }

    var name = current[2..];
    if equals >= 0 { name = current[2..equals]; }
    if name != argument.name { return gander::ParserResult.noMatch; }

    if equals >= 0 {
        ctx.fail("Flag does not take a value: ", current);
        return gander::ParserResult.failed;
    }

    ctx.record(argument.name, "true");
    ctx.advance();
    gander::ParserResult.matched
}
