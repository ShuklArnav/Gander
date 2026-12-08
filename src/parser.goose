/*********************** Namespace `gander` ***********************/

namespace gander;

/**********************/
/* Parser dispatch    */
/**********************/

// Expand the user's parser enum and call the matching `parsing::parser`
// overload. This is flat: a parser never calls another parser as a fallback.
fn dispatchParser(
    kind:     parsing::parsers,
    argument: Argument,
    ctx:      ParserContext&,
) -> ParserResult {
    match kind {
        const for <NAME, VARIANT> in variants<parsing::parsers> {
            VARIANT value => parsing::parser(value, argument, ctx),
        },
    }
}

/**********************/
/* Session management */
/**********************/

fn loadArguments(session: ParseSession&, source) {
    // Append all token text first. Growable buffers may relocate while they
    // grow, so token views are created only after the buffer is complete.
    var starts:  i64[>..] = [];
    var lengths: i64[>..] = [];
    for token in source {
        starts.push(session.text.len);
        lengths.push(token.len);
        session.text.append(token);
    }
    for index in 0..starts.len {
        session.tokens.push(session.text[starts[index]..starts[index] + lengths[index]]);
    }
}

fn setParseError(
    session: ParseSession&,
    command: CommandRef,
    message: const u8[:],
) {
    if session.errorText.len != 0 { return; }
    let start = session.errorBuffer.len;
    session.errorBuffer.append(message);
    session.errorText = session.errorBuffer[start..];
    let link: CommandPtr = command;
    session.errorCommand .= link;
}

fn setParseError(
    session: ParseSession&,
    command: CommandRef,
    message: const u8[:],
    detail:  const u8[:],
) {
    if session.errorText.len != 0 { return; }
    let start = session.errorBuffer.len;
    format(session.errorBuffer, message, detail);
    session.errorText = session.errorBuffer[start..];
    let link: CommandPtr = command;
    session.errorCommand .= link;
}

fn fail(
    session: ParseSession&,
    command: CommandRef,
    message: const u8[:],
) -> bool {
    setParseError(session, command, message);
    false
}

fn fail(
    session: ParseSession&,
    command: CommandRef,
    message: const u8[:],
    detail:  const u8[:],
) -> bool {
    setParseError(session, command, message, detail);
    false
}

fn requestHelp(session: ParseSession&, command: CommandRef) {
    session.helpRequested = true;
    let link: CommandPtr = command;
    session.helpCommand .= link;
}

/*********************/
/* Default traversal */
/*********************/

fn findChild(command: CommandRef, name: const u8[:]) -> CommandPtr {
    for child in command._commands {
        assert(child);
        if child.name == name { return child; }
    }
    null
}

fn canSelectChild(command: CommandRef, positionalIndex: i64) -> bool {
    for index in positionalIndex..command._positionals.len {
        let argument = command._arguments[command._positionals[index]];
        if argument.required { return false; }
    }
    true
}

fn findArgumentIndex(command: CommandRef, name: const u8[:]) -> i64 {
    for index in 0..command._arguments.len {
        if command._arguments[index].name == name { return index; }
    }
    -1
}

// Walk the token list once, keeping the current command's schema active. Root
// arguments are live until a child is selected; after that the child's schema
// is the only one that parses tokens.
fn parseTokens(root: CommandRef, session: ParseSession&) -> bool {
    let rootLink: CommandPtr = root;
    session.selected.push(rootLink);

    var command .= root;
    var positionalIndex: i64 = 0;
    var optionsEnabled = true;
    var i: i64 = 0;
    if session.tokens.len > 0 { i = 1; }

    while i < session.tokens.len {
        let current = session.tokens[i];

        if optionsEnabled && current == "--" {
            optionsEnabled = false;
            i += 1;
            continue;
        }

        if optionsEnabled && (current == "--help" || current == "-h") {
            requestHelp(session, command);
            return true;
        }

        if optionsEnabled {
            var matched = false;
            for index in command._options {
                let argument = command._arguments[index];
                var ctx = ParserContext {
                    session,
                    command,
                    i,
                    optionsEnabled,
                };
                let result = dispatchParser(argument.kind, argument, ctx);
                if result == ParserResult.matched {
                    i = ctx.index;
                    matched = true;
                    break;
                } else if result == ParserResult.failed {
                    return false;
                } else if result == ParserResult.help {
                    requestHelp(session, command);
                    return true;
                }
            }
            if matched { continue; }

            // An option-like token that no parser claimed is an error, not a
            // positional. After `--`, the same token is ordinary positional
            // input because `optionsEnabled` is false.
            if current.len > 1 && current[0] == '-' {
                return fail(session, command, "Unknown option: ", current);
            }

            let child = findChild(command, current);
            if child && canSelectChild(command, positionalIndex) {
                let childLink: CommandPtr = child;
                session.selected.push(childLink);
                command .= child;
                positionalIndex = 0;
                i += 1;
                continue;
            }
        }

        if positionalIndex >= command._positionals.len {
            return fail(session, command, "Unexpected argument: ", current);
        }

        let argumentIndex = command._positionals[positionalIndex];
        let argument = command._arguments[argumentIndex];
        var ctx = ParserContext {
            session,
            command,
            i,
            optionsEnabled,
        };
        let result = dispatchParser(argument.kind, argument, ctx);
        if result == ParserResult.matched {
            positionalIndex += 1;
            i = ctx.index;
            continue;
        } else if result == ParserResult.failed {
            return false;
        } else if result == ParserResult.help {
            requestHelp(session, command);
            return true;
        }

        return fail(session, command, "Unexpected argument: ", current);
    }

    true
}

/*********************/
/* Validation        */
/*********************/

fn hasParsedValue(
    session: ParseSession&,
    command: CommandRef,
    name:    const u8[:],
) -> bool {
    for parsed in session.values {
        if sameCommand(parsed.command, command) && parsed.name == name {
            return true;
        }
    }
    false
}

fn validateCommand(command: CommandRef, session: ParseSession&) -> bool {
    for parsed in session.values {
        if !sameCommand(parsed.command, command) { continue; }
        let index = findArgumentIndex(command, parsed.name);
        if index < 0 {
            return fail(session, command, "Unknown argument: ", parsed.name);
        }
        let argument = command._arguments[index];
        if !validArgumentValue(argument, parsed.text) {
            if argument.role == ArgumentRole.positional {
                return fail(session, command, "Invalid value for positional: ", argument.name);
            }
            return fail(session, command, "Invalid value for --", argument.name);
        }
    }

    for argument in command._arguments {
        if !argument.required || hasParsedValue(session, command, argument.name) {
            continue;
        }
        if argument.role == ArgumentRole.positional {
            return fail(session, command, "Missing positional argument: ", argument.name);
        }
        return fail(session, command, "Missing required option: --", argument.name);
    }

    true
}

fn validateParse(session: ParseSession&) -> bool {
    for link in session.selected {
        assert(link);
        if !validateCommand(link, session) { return false; }
    }
    true
}

/*********************/
/* Public parse      */
/*********************/

var lastParseErrorBuffer: u8[>..]     = [];
var lastParseError:       const u8[:] = "";

fn rememberParseError(text: const u8[:]) {
    if text.len == 0 {
        lastParseError = "";
        return;
    }
    let start = lastParseErrorBuffer.len;
    lastParseErrorBuffer.append(text);
    lastParseError = lastParseErrorBuffer[start..];
}

// Parse and validate an explicit argument list. This is the standalone helper
// used by tests and by callers that want the parse result without dispatch.
fn parse(command: CommandRef, source) -> bool {
    resetComposedValues();
    var session = ParseSession { .. };
    loadArguments(session, source);

    var ok = parseTokens(command, session);
    if ok && !session.helpRequested {
        ok = validateParse(session);
    }
    if !ok && session.errorText.len == 0 {
        setParseError(session, command, "Argument parsing failed");
    }

    rememberParseError(session.errorText);
    session.errorText.len == 0
}

fn parseError() -> const u8[:] {
    lastParseError
}
