/*********************** Namespace `gander` ***********************/

namespace gander;

// Declare a trailing argument. When `marker` appears, that token and every
// remaining token are captured. The capture is optional: check
// `isProvided(name)` to tell whether the marker appeared.
//
// Add `sentinel` to `parsing::parsers`. The marker is stored as the argument's
// parser metadata, so it does not need a payload in the enum.
//
// The marker cannot be `--`, `-h`, or `--help`; the parser core handles those
// tokens itself. Capturing stops command selection because the parser consumes
// every token after the marker.
fn sentinel(
    name:   const u8[:],
    marker: const u8[:],
    desc:   const u8[:] = "",
) -> Argument {
    if marker.len == 0 { abort("sentinel marker must not be empty"); }

    makeDefaultArgument<const u8[:]>(
        name,
        parsing::parsers.sentinel,
        ArgumentRole.named,
        "",
        desc,
        marker,
    )
}

fn appendSentinelLength(out: u8[>..]&, count: i64) {
    out.push((count & 0xFF) as u8);
    out.push(((count >> 8) & 0xFF) as u8);
    out.push(((count >> 16) & 0xFF) as u8);
    out.push(((count >> 24) & 0xFF) as u8);
}

fn parsing::parser(
    _:        parsing::parsers.sentinel,
    argument: gander::Argument,
    ctx:      gander::ParserContext&,
) -> gander::ParserResult {
    if ctx.token() != argument.meta { return gander::ParserResult.noMatch; }

    // Encode each captured token with a 32-bit length prefix so no delimiter can
    // collide with token text.
    var encoded: u8[>..] = [];
    for index in ctx.index + 1..ctx.session.tokens.len {
        let token = ctx.session.tokens[index];
        gander::appendSentinelLength(encoded, token.len);
        encoded.append(token);
    }

    ctx.recordComposed(argument.name, encoded);
    ctx.advance(ctx.session.tokens.len - ctx.index);
    gander::ParserResult.matched
}

// Decode the value recorded by a `sentinel` argument.
fn sentinelTokens(text: const u8[:]) -> const u8[:][>..] {
    var tokens: const u8[:][>..] = [];
    var index:  i64              = 0;

    while index < text.len {
        if index + 4 > text.len { abort("invalid sentinel value"); }

        var count: i64 = 0;
        var shift: i64 = 0;
        for i in 4 {
            count |= (text[index + i] as i64) << shift;
            shift += 8;
        }
        index += 4;

        if count < 0 || index + count > text.len {
            abort("invalid sentinel value");
        }
        tokens.push(text[index..index + count]);
        index += count;
    }

    tokens
}
