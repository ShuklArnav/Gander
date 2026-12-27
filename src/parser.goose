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
    // `session.text` is grow-only, so token views stay valid as text grows.
    for token in source {
        let start = session.text.len;
        session.text.append(token);
        session.tokens.push(session.text[start..]);
    }
}

fn setParseError(
    session: ParseSession&,
    command: CommandLink&,
    message: const u8[:],
) {
    if session.errorText.len != 0 { return; }
    let start = session.errorBuffer.len;
    session.errorBuffer.append(message);
    session.errorText = session.errorBuffer[start..];
    let link: CommandLink? = commandpool.items[command._id];
    session.errorCommand .= link;
}

fn setParseError(
    session: ParseSession&,
    command: CommandLink&,
    message: const u8[:],
    detail:  const u8[:],
) {
    if session.errorText.len != 0 { return; }
    let start = session.errorBuffer.len;
    format(session.errorBuffer, message, detail);
    session.errorText = session.errorBuffer[start..];
    let link: CommandLink? = commandpool.items[command._id];
    session.errorCommand .= link;
}

fn fail(
    session: ParseSession&,
    command: CommandLink&,
    message: const u8[:],
) -> bool {
    setParseError(session, command, message);
    false
}

fn fail(
    session: ParseSession&,
    command: CommandLink&,
    message: const u8[:],
    detail:  const u8[:],
) -> bool {
    setParseError(session, command, message, detail);
    false
}

fn requestHelp(session: ParseSession&, command: CommandLink&) {
    session.helpRequested = true;
    let link: CommandLink? = commandpool.items[command._id];
    session.helpCommand .= link;
}

/*********************/
/* Default traversal */
/*********************/

fn findChild(command: CommandLink&, name: const u8[:]) -> Command? {
    let index = command._commands.find_index() {
        assert(it);
        hasName(it.names, name)
    };
    if index < 0 { return null; }
    command._commands[index]
}

fn canSelectChild(command: CommandLink&, positionalIndex: i64) -> bool {
    var seen: i64 = 0;
    for argument in command._arguments {
        if getArgumentTypeName(argument.kind) != "positional" { continue; }
        if seen >= positionalIndex && argument.required { return false; }
        seen += 1;
    }
    true
}

fn findPositionalArgument(command: CommandLink&, positionalIndex: i64) -> i64 {
    var seen: i64 = 0;
    for i in 0..command._arguments.len {
        if getArgumentTypeName(command._arguments[i].kind) != "positional" { continue; }
        if seen == positionalIndex { return i; }
        seen += 1;
    }
    -1
}

fn findArgumentIndex(command: CommandLink&, name: const u8[:]) -> i64 {
    command._arguments.find_index() { it.names[0] == name }
}

// Walk the token list once, keeping the current command's schema active. Root
// arguments are live until a child is selected; after that the child's schema
// is the only one that parses tokens.
fn parseTokens(root: CommandLink&, session: ParseSession&) -> bool {
    let rootLink: CommandLink? = commandpool.items[root._id];
    session.selected.push(rootLink);

    var command .= commandpool.items[root._id];
    var positionalIndex: i64 = 0;
    var i:               i64 = 1;

    while i < session.tokens.len {
        let current = session.tokens[i];

        if current == "--help" || current == "-h" {
            requestHelp(session, command);
            return true;
        }

        var matched = false;
        for argument in command._arguments {
            if getArgumentTypeName(argument.kind) == "positional" { continue; }
            var ctx = ParserContext {
                session,
                command,
                i,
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
        // positional.
        if current.len > 1 && current[0] == '-' {
            return fail(session, command, "Unknown option: ", current);
        }

        let child = findChild(command, current);
        if child && canSelectChild(command, positionalIndex) {
            let childLink: CommandLink? = commandpool.items[child._id];
            session.selected.push(childLink);
            command .= commandpool.items[child._id];
            positionalIndex = 0;
            i += 1;
            continue;
        }

        let argumentIndex = findPositionalArgument(command, positionalIndex);
        if argumentIndex < 0 {
            return fail(session, command, "Unexpected argument: ", current);
        }

        let argument = command._arguments[argumentIndex];
        var ctx = ParserContext {
            session,
            command,
            i,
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

fn validateCommand(command: CommandLink&, session: ParseSession&) -> bool {
    var parsedArguments = dictionary<i64, bool> {};
    for parsed in session.values {
        if !sameCommand(parsed.command, command) { continue; }
        let index = findArgumentIndex(command, parsed.name);
        if index < 0 {
            return fail(session, command, "Unknown argument: ", parsed.name);
        }
        parsedArguments.insert(index, true);
    }

    for i in 0..command._arguments.len {
        let argument = command._arguments[i];
        if !argument.required || parsedArguments.contains(i) {
            continue;
        }
        return fail(session, command, str(
            "Missing required argument: (",
            getArgumentTypeName(argument.kind),
            ") ",
            argument.names[0],
        ));
    }

    true
}

fn getArgumentTypeName(arg: parsing::parsers) {
    return match arg {
        const for <N, V> in variants<parsing::parsers> {
            V _ => N,
        },
    };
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
fn parse(command: CommandLink&, source) -> bool {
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
