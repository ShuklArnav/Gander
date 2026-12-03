/*********************** Namespace `gander` ***********************/

namespace gander;

/******************/
/* Parser state   */
/******************/

struct ParsedOption {
    command:  CommandLink,
    name:     const u8[:],
    value:    const u8[:],
    kind:     ArgumentKind,
    argument: i64,
}

struct ParsedPositional {
    command:  CommandLink,
    index:    i64,
    value:    const u8[:],
    argument: i64,
}

root struct ParseState {
    options:          ParsedOption[>..]     = [],
    positionals:      ParsedPositional[>..] = [],
    commands:         CommandLink[>..]      = [],
    text:             u8[>..]               = [],
    error:            u8[>..]               = [],
    errorValue:       const u8[:]           = "",
    errorCommand:     CommandLink           = null,
    helpCommand:      CommandLink           = null,
    helpRequested:    bool                  = false,
    optionsStart:     i64                   = 0,
    positionalsStart: i64                   = 0,
    commandsStart:    i64                   = 0,
}

var parseState = ParseState { .. };

// Start a fresh parse. The backing arrays stay append-only so slices handed
// to custom parsers remain valid; each run only observes its own suffix.
fn beginParse() {
    parseState.optionsStart = parseState.options.len;
    parseState.positionalsStart = parseState.positionals.len;
    parseState.commandsStart = parseState.commands.len;
    parseState.errorValue = "";
    parseState.errorCommand .= null;
    parseState.helpCommand .= null;
    parseState.helpRequested = false;
}

fn persistText(value: const u8[:]) -> const u8[:] {
    let start = parseState.text.len;
    parseState.text.append(value);
    parseState.text[start..]
}

fn copyArguments(
    args,
    text:  u8[>..]&,
    views: u8[:][>..]&,
) -> u8[:][:] {
    let start = views.len;
    for i in 0..args.len {
        let textStart = text.len;
        text.append(args[i]);
        views.push(text[textStart..]);
    }
    views[start..]
}

/**********************/
/* Recording helpers  */
/**********************/

// Store a selected command for dispatch after parsing succeeds.
fn recordCommand(command: Command&) {
    let link: CommandLink = command;
    parseState.commands.push(link);
}

fn findOptionIndex(command: Command&, name: const u8[:]) -> i64 {
    for index in command._options {
        let argument = command._arguments[index];
        if argument.name == name { return index; }
    }
    -1
}

// Store a parsed option value for a custom parser.
fn recordOption(
    command: Command&,
    name:    const u8[:],
    value:   const u8[:],
) {
    let index = findOptionIndex(command, name);
    let link: CommandLink = command;
    parseState.options.push(ParsedOption {
        link,
        persistText(name),
        persistText(value),
        ArgumentKind.option,
        index,
    });
}

// Store a parsed flag for a custom parser.
fn recordFlag(command: Command&, name: const u8[:]) {
    let index = findOptionIndex(command, name);
    let link: CommandLink = command;
    parseState.options.push(ParsedOption {
        link,
        persistText(name),
        "",
        ArgumentKind.flag,
        index,
    });
}

// Store a parsed positional value for a custom parser.
fn recordPositional(
    command: Command&,
    index:   i64,
    value:   const u8[:],
) {
    var argument = -1;
    if index >= 0 && index < command._positionals.len {
        argument = command._positionals[index];
    }
    let link: CommandLink = command;
    parseState.positionals.push(ParsedPositional {
        link,
        index,
        persistText(value),
        argument,
    });
}

// Set the error reported by `parseError`.
fn setParseError(message: const u8[:]) {
    if parseState.errorValue.len == 0 {
        let start = parseState.error.len;
        parseState.error.append(message);
        parseState.errorValue = parseState.error[start..];
    }
}

// Request help output for a command from a custom parser.
fn requestHelp(command: Command&) {
    parseState.helpRequested = true;
    parseState.helpCommand .= command;
}

fn fail(command: Command&, message: const u8[:]) -> bool {
    setParseError(message);
    parseState.errorCommand .= command;
    false
}

fn fail(
    command: Command&,
    message: const u8[:],
    detail:  const u8[:],
) -> bool {
    if parseState.errorValue.len == 0 {
        let start = parseState.error.len;
        format(parseState.error, message, detail);
        parseState.errorValue = parseState.error[start..];
    }
    parseState.errorCommand .= command;
    false
}

/*********************/
/* Default parser    */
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

fn recordParsedOption(
    command: Command&,
    index:   i64,
    name:    const u8[:],
    value:   const u8[:],
    kind:    ArgumentKind,
) {
    let link: CommandLink = command;
    parseState.options.push(ParsedOption {
        link,
        persistText(name),
        persistText(value),
        kind,
        index,
    });
}

// Parse arguments for a command and its selected subcommands.
recursive fn parseCommand(
    command: Command&,
    args:    u8[:][:],
    start:   i64,
) -> bool {
    var i = start;
    var positionalIndex = 0;
    var optionsEnabled = true;

    while i < args.len {
        let token = args[i];

        if optionsEnabled && token == "--" {
            optionsEnabled = false;
            i += 1;
            continue;
        }

        if optionsEnabled && (token == "--help" || token == "-h") {
            requestHelp(command);
            return true;
        }

        if optionsEnabled && token.len > 1 && token[0] == '-' {
            let longOption = token.len > 2 && token[1] == '-';
            var nameStart = 1;
            if longOption { nameStart = 2; }

            var equals = -1;
            var j = nameStart;
            while j < token.len {
                if token[j] == '=' {
                    equals = j;
                    break;
                }
                j += 1;
            }

            var name = token[nameStart..];
            if equals >= 0 { name = token[nameStart..equals]; }
            let index = findOptionIndex(command, name);
            if index < 0 {
                return fail(command, "Unknown option: ", token);
            }

            let argument = command._arguments[index];
            if argument.kind == ArgumentKind.flag {
                if equals >= 0 {
                    return fail(command, "Flag does not take a value: ", token);
                }
                recordParsedOption(
                    command,
                    index,
                    argument.name,
                    "",
                    ArgumentKind.flag,
                );
            } else {
                var value: const u8[:];
                if equals >= 0 {
                    value = token[equals + 1..];
                } else {
                    if i + 1 >= args.len {
                        return fail(
                            command,
                            "Missing value for option: --",
                            argument.name,
                        );
                    }
                    i += 1;
                    value = args[i];
                }
                recordParsedOption(
                    command,
                    index,
                    argument.name,
                    value,
                    ArgumentKind.option,
                );
            }

            i += 1;
            continue;
        }

        if optionsEnabled {
            let child = findChild(command, token);
            if child && canSelectChild(command, positionalIndex) {
                let link: CommandLink = child;
                parseState.commands.push(link);
                return parseCommand(child, args, i + 1);
            }
        }

        if positionalIndex >= command._positionals.len {
            return fail(command, "Unexpected argument: ", token);
        }

        let argumentIndex = command._positionals[positionalIndex];
        let link: CommandLink = command;
        parseState.positionals.push(ParsedPositional {
            link,
            positionalIndex,
            persistText(token),
            argumentIndex,
        });
        positionalIndex += 1;
        i += 1;
    }

    true
}

// Parse a copied argument list, skipping the process name at index 0.
fn parseMutable(command: Command&, args: u8[:][:]) -> bool {
    var start = 0;
    if args.len > 0 { start = 1; }
    parseCommand(command, args, start)
}

// Parse process-style arguments (including argv[0]).
fn parse(command: Command&, args) -> bool {
    var text:  u8[>..]    = [];
    var views: u8[:][>..] = [];
    beginParse();
    let copied = copyArguments(args, text, views);
    if !parseMutable(command, copied) {
        return false;
    }
    if !parseState.helpRequested && !validateParsedArguments() {
        return false;
    }
    true
}

/*********************/
/* Validation        */
/*********************/

fn isSelectedCommand(command: Command&) -> bool {
    for selected in parseState.commands[parseState.commandsStart..] {
        assert(selected);
        if sameCommand(selected, command) { return true; }
    }
    false
}

fn validateParsedArguments() -> bool {
    for parsed in parseState.options[parseState.optionsStart..] {
        let link = parsed.command;
        assert(link);
        if !isSelectedCommand(link) {
            return fail(link, "Argument recorded for an unselected command");
        }
        if parsed.argument < 0 {
            if parsed.kind == ArgumentKind.flag {
                return fail(link, "Unknown flag: --", parsed.name);
            }
            return fail(link, "Unknown option: --", parsed.name);
        }
        let argument = link._arguments[parsed.argument];
        if argument.kind != parsed.kind {
            return fail(link, "Wrong argument kind for --", parsed.name);
        }
        if parsed.kind == ArgumentKind.option
            && !validArgumentValue(argument.valueType, parsed.value) {
            return fail(link, "Invalid value for --", argument.name);
        }
    }

    for parsed in parseState.positionals[parseState.positionalsStart..] {
        let link = parsed.command;
        assert(link);
        if !isSelectedCommand(link) {
            return fail(link, "Argument recorded for an unselected command");
        }
        if parsed.index < 0 || parsed.index >= link._positionals.len {
            return fail(link, "Positional index outside command schema");
        }
        if parsed.argument < 0 {
            return fail(link, "Positional index outside command schema");
        }
        let argument = link._arguments[parsed.argument];
        if !validArgumentValue(argument.valueType, parsed.value) {
            return fail(link, "Invalid value for positional: ", argument.name);
        }
    }

    for link in parseState.commands[parseState.commandsStart..] {
        assert(link);
        var seen: bool[>..] = [];
        for i in 0..link._arguments.len {
            seen.push(false);
        }
        for parsed in parseState.options[parseState.optionsStart..] {
            if sameCommand(parsed.command, link) && parsed.argument >= 0 {
                seen[parsed.argument] = true;
            }
        }
        for parsed in parseState.positionals[parseState.positionalsStart..] {
            if sameCommand(parsed.command, link) && parsed.argument >= 0 {
                seen[parsed.argument] = true;
            }
        }
        for index in 0..link._arguments.len {
            let argument = link._arguments[index];
            if !argument.required || seen[index] {
                continue;
            }
            if argument.kind == ArgumentKind.positional {
                return fail(
                    link,
                    "Missing positional argument: ",
                    argument.name,
                );
            }
            return fail(link, "Missing required option: --", argument.name);
        }
    }

    true
}

fn parseError() -> const u8[:] {
    parseState.errorValue
}
