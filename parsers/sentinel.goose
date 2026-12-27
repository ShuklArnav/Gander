// A trailing capture argument. Add `sentinel { marker: const u8[:] }` to
// `parsing::parsers`.
//
// When `marker` appears, it and every remaining token are captured. The
// capture is optional: `ctx.getSource(name)` reports `commandline` when the
// marker appeared and `default` when it was omitted. The marker cannot be
// empty, and markers `-h` and `--help` are handled by the core.
//
// Sentinel values use a tagged, length-prefixed encoding so no delimiter can
// collide with token text. Captured values encode each token; an absent value
// has empty default text and decodes to no tokens. Read them with
// `sentinelTokens`:
// `let tokens, valid = sentinelTokens(ctx.getArg<const u8[:]>(name));`.
fn sentinel(
    name:   const u8[:],
    marker: const u8[:],
    desc:   const u8[:] = "",
) -> gander::Argument {
    if marker.len == 0 { abort("sentinel marker must not be empty"); }
    if marker == "-h" || marker == "--help" {
        abort("sentinel marker is reserved");
    }

    return gander::makeDefaultArgument<const u8[:]>(
        [name],
        parsing::parsers.sentinel { marker: marker, .. },
        "",
        desc,
    );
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

fn parsing::parser(
    _:        parsing::parsers.sentinel,
    argument: gander::Argument,
    ctx:      gander::ParserContext&,
) -> gander::ParserResult {
    let marker = match argument.kind {
        sentinel s => { s.marker },
        _ => { return gander::ParserResult.noMatch },
    };
    if ctx.token() != marker { return gander::ParserResult.noMatch; }

    // Append the encoded capture to the session text so recorded views stay
    // valid beyond this parser call.
    let start = ctx.session.text.len;
    for index in ctx.index + 1..ctx.session.tokens.len {
        let token = ctx.session.tokens[index];
        appendSentinelLength(ctx.session.text, token.len);
        ctx.session.text.append(token);
    }

    ctx.record(argument.names[0], ctx.session.text[start..]);
    ctx.advance(ctx.session.tokens.len - ctx.index);
    gander::ParserResult.matched
}

// Decode the text recorded by a `sentinel` argument. Read the raw text with
// `ctx.getArg<const u8[:]>(name)` and pass it here:
// `let tokens, valid = sentinelTokens(ctx.getArg<const u8[:]>(name));`.
fn sentinelTokens(text: const u8[:]) -> const u8[:][>..], bool {
    var tokens: const u8[:][>..] = [];
    if text.len == 0 { return tokens, true; }

    var index: i64 = 0;
    while index < text.len {
        let count, ok = readSentinelLength(text, index);
        if !ok || count < 0 { return tokens, false; }
        index += 4;
        if index + count > text.len { return tokens, false; }

        tokens.push(text[index..index + count]);
        index += count;
    }
    return tokens, true;
}
