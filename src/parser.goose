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
    command: Command&,
    message: const u8[:],
) {
    if session.errorText.len != 0 { return; }
    let start = session.errorBuffer.len;
    session.errorBuffer.append(message);
    session.errorText = session.errorBuffer[start..];
    let link: Command? = command;
    session.errorCommand .= link;
}

fn setParseError(
    session: ParseSession&,
    command: Command&,
    message: const u8[:],
    detail:  const u8[:],
) {
    if session.errorText.len != 0 { return; }
    let start = session.errorBuffer.len;
    format(session.errorBuffer, message, detail);
    session.errorText = session.errorBuffer[start..];
    let link: Command? = command;
    session.errorCommand .= link;
}

fn fail(
    session: ParseSession&,
    command: Command&,
    message: const u8[:],
) -> bool {
    setParseError(session, command, message);
    false
}

fn fail(
    session: ParseSession&,
    command: Command&,
    message: const u8[:],
    detail:  const u8[:],
) -> bool {
    setParseError(session, command, message, detail);
    false
}

fn requestHelp(session: ParseSession&, command: Command&) {
    session.helpRequested = true;
    let link: Command? = command;
    session.helpCommand .= link;
}

/*********************/
/* Default traversal */
/*********************/

fn findChild(command: Command&, name: const u8[:]) -> Command? {
    for child in command._commands {
        assert(child);
        if child.name == name { return child; }
    }
    null
}

fn canSelectChild(command: Command&, positionalIndex: i64) -> bool {
    for index in positionalIndex..command._positionals.len {
        let argument = command._arguments[command._positionals[index]];
        if argument.required { return false; }
    }
    true
}

fn findArgumentIndex(command: Command&, name: const u8[:]) -> i64 {
    command._arguments.find_index() { it.name == name }
}

// Walk the token list once, keeping the current command's schema active. Root
// arguments are live until a child is selected; after that the child's schema
// is the only one that parses tokens.
fn parseTokens(root: Command&, session: ParseSession&) -> bool {
    let rootLink: Command? = root;
    session.selected.push(rootLink);

    var command .= root;
    var positionalIndex: i64 = 0;
    var i:               i64 = 0;
    if session.tokens.len > 0 { i = 1; }

    while i < session.tokens.len {
        let current = session.tokens[i];

        if current == "--help" || current == "-h" {
            requestHelp(session, command);
            return true;
        }

        var matched = false;
        for index in command._options {
            let argument = command._arguments[index];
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
            let childLink: Command? = child;
            session.selected.push(childLink);
            command .= child;
            positionalIndex = 0;
            i += 1;
            continue;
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

fn validateCommand(command: Command&, session: ParseSession&) -> bool {
    var parsedNames = dictionary<const u8[:], bool> {};
    for parsed in session.values {
        if !sameCommand(parsed.command, command) { continue; }
        if findArgumentIndex(command, parsed.name) < 0 {
            return fail(session, command, "Unknown argument: ", parsed.name);
        }
        parsedNames.insert(parsed.name, true);
    }

    for argument in command._arguments {
        if !argument.required || parsedNames.contains(argument.name) {
            continue;
        }
        if argument.kind == parsing::parsers.positional {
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
fn parse(command: Command&, source) -> bool {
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
