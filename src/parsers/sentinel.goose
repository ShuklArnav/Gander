// A trailing capture argument. Add `sentinel` to `parsing::parsers`.
//
// When `marker` appears, it and every remaining token are captured. The
// capture is optional: `ctx.getSource(name)` reports `commandline` when the
// marker appeared and `default` when it was omitted. The marker cannot be
// empty, and markers `--`, `-h`, and `--help` are handled by the core.
//
// Sentinel values use a tagged, length-prefixed encoding so no delimiter can
// collide with token text. Captured values encode each token; absent values
// store the marker descriptor and decode to no tokens.
fn sentinel(
    name:   const u8[:],
    marker: const u8[:],
    desc:   const u8[:] = "",
) -> gander::Argument {
    if marker.len == 0 { abort("sentinel marker must not be empty"); }
    if marker == "--" || marker == "-h" || marker == "--help" {
        abort("sentinel marker is reserved");
    }

    var defaultText: u8[>..] = [];
    defaultText.push(1);
    appendSentinelLength(defaultText, marker.len);
    defaultText.append(marker);

    const for <NAME, VARIANT> in variants<parsing::parsers> {
        const if NAME == "sentinel" {
            return gander::makeDefaultArgument<const u8[:]>(
                name,
                VARIANT,
                defaultText,
                desc,
            );
        }
    }
    abort("parsing::parsers must declare a sentinel variant");
}

fn appendSentinelLength(out: u8[>..]&, count: i64) {
    out.push((count & 0xFF) as u8);
    out.push(((count >> 8) & 0xFF) as u8);
    out.push(((count >> 16) & 0xFF) as u8);
    out.push(((count >> 24) & 0xFF) as u8);
}

fn readSentinelLength(text: const u8[:], index: i64) -> i64, bool {
    if index + 4 > text.len { return 0, false; }

    var count: i64 = 0;
    var shift: i64 = 0;
    for i in 4 {
        count |= (text[index + i] as i64) << shift;
        shift += 8;
    }
    return count, true;
}

fn sentinelMarker(text: const u8[:]) -> const u8[:], bool {
    if text.len < 5 || text[0] != 1 { return "", false; }

    let count, ok = readSentinelLength(text, 1);
    if !ok || count < 0 || 5 + count != text.len {
        return "", false;
    }
    return text[5..], true;
}

fn parsing::parser<K>(
    _:        K,
    argument: gander::Argument,
    ctx:      gander::ParserContext&,
) -> gander::ParserResult {
    if argument.kind != parsing::parsers.sentinel {
        return gander::ParserResult.noMatch;
    }
    let marker, valid = sentinelMarker(argument.defaultText);
    if !valid { return gander::ParserResult.noMatch; }
    if ctx.token() != marker { return gander::ParserResult.noMatch; }

    // Append the encoded capture to the session text so recorded views stay
    // valid beyond this parser call.
    let start = ctx.session.text.len;
    ctx.session.text.push(2);
    for index in ctx.index + 1..ctx.session.tokens.len {
        let token = ctx.session.tokens[index];
        appendSentinelLength(ctx.session.text, token.len);
        ctx.session.text.append(token);
    }

    ctx.record(argument.name, ctx.session.text[start..]);
    ctx.advance(ctx.session.tokens.len - ctx.index);
    gander::ParserResult.matched
}

// Decode the value recorded by a `sentinel` argument.
fn gander::sentinelTokens(text: const u8[:]) -> const u8[:][>..] {
    var tokens: const u8[:][>..] = [];
    if text.len == 0 { abort("invalid sentinel value"); }

    if text[0] == 1 {
        // Default marker descriptor: validates but captures no tokens.
        let count, ok = readSentinelLength(text, 1);
        if !ok || count < 0 || 5 + count != text.len {
            abort("invalid sentinel value");
        }
        return tokens;
    }
    if text[0] != 2 { abort("invalid sentinel value"); }

    var index: i64 = 1;
    while index < text.len {
        let count, ok = readSentinelLength(text, index);
        if !ok || count < 0 { abort("invalid sentinel value"); }
        index += 4;
        if index + count > text.len { abort("invalid sentinel value"); }

        tokens.push(text[index..index + count]);
        index += count;
    }
    tokens
}
