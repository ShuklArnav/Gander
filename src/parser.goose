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
    options:           ParsedOption[>..]     = [],
    positionals:       ParsedPositional[>..] = [],
    commands:          CommandLink[>..]      = [],
    text:              u8[>..]               = [],
    error:             u8[>..]               = [],
    error_value:       const u8[:]           = "",
    error_command:     CommandLink           = null,
    help_command:      CommandLink           = null,
    help_requested:    bool                  = false,
    options_start:     i64                   = 0,
    positionals_start: i64                   = 0,
    commands_start:    i64                   = 0,
}

var parse_state = ParseState { .. };

/// Start a fresh parse. The backing arrays stay append-only so slices handed
/// to custom parsers remain valid; each run only observes its own suffix.
fn begin_parse() {
    parse_state.options_start = parse_state.options.len;
    parse_state.positionals_start = parse_state.positionals.len;
    parse_state.commands_start = parse_state.commands.len;
    parse_state.error_value = "";
    parse_state.error_command .= null;
    parse_state.help_command .= null;
    parse_state.help_requested = false;
}

fn persist_text(value: const u8[:]) -> const u8[:] {
    let start = parse_state.text.len;
    parse_state.text.append(value);
    parse_state.text[start..]
}

fn copy_arguments(
    args,
    text:  u8[>..]&,
    views: u8[:][>..]&,
) -> u8[:][:] {
    let start = views.len;
    for i in 0..args.len {
        let text_start = text.len;
        text.append(args[i]);
        views.push(text[text_start..]);
    }
    views[start..]
}

/**********************/
/* Recording helpers  */
/**********************/

/// Store a selected command for dispatch after parsing succeeds.
fn record_command(command: Command&) {
    let link: CommandLink = command;
    parse_state.commands.push(link);
}

fn find_option_index(command: Command&, name: const u8[:]) -> i64 {
    for index in command._options {
        let argument = command._arguments[index];
        if argument.name == name { return index; }
    }
    -1
}

/// Store a parsed option value for a custom parser.
fn record_option(
    command: Command&,
    name:    const u8[:],
    value:   const u8[:],
) {
    let index = find_option_index(command, name);
    let link: CommandLink = command;
    parse_state.options.push(ParsedOption {
        link,
        persist_text(name),
        persist_text(value),
        ArgumentKind.option,
        index,
    });
}

/// Store a parsed flag for a custom parser.
fn record_flag(command: Command&, name: const u8[:]) {
    let index = find_option_index(command, name);
    let link: CommandLink = command;
    parse_state.options.push(ParsedOption {
        link,
        persist_text(name),
        "",
        ArgumentKind.flag,
        index,
    });
}

/// Store a parsed positional value for a custom parser.
fn record_positional(
    command: Command&,
    index:   i64,
    value:   const u8[:],
) {
    var argument = -1;
    if index >= 0 && index < command._positionals.len {
        argument = command._positionals[index];
    }
    let link: CommandLink = command;
    parse_state.positionals.push(ParsedPositional {
        link,
        index,
        persist_text(value),
        argument,
    });
}

/// Set the error reported by `parse_error`.
fn set_parse_error(message: const u8[:]) {
    if parse_state.error_value.len == 0 {
        let start = parse_state.error.len;
        parse_state.error.append(message);
        parse_state.error_value = parse_state.error[start..];
    }
}

/// Request help output for a command from a custom parser.
fn request_help(command: Command&) {
    parse_state.help_requested = true;
    parse_state.help_command .= command;
}

fn fail(command: Command&, message: const u8[:]) -> bool {
    set_parse_error(message);
    parse_state.error_command .= command;
    false
}

fn fail(
    command: Command&,
    message: const u8[:],
    detail:  const u8[:],
) -> bool {
    if parse_state.error_value.len == 0 {
        let start = parse_state.error.len;
        format(parse_state.error, message, detail);
        parse_state.error_value = parse_state.error[start..];
    }
    parse_state.error_command .= command;
    false
}

/*********************/
/* Default parser    */
/*********************/

fn find_child(command: Command&, name: const u8[:]) -> Command? {
    for child in command._commands {
        assert(child);
        if child.name == name { return child; }
    }
    null
}

fn can_select_child(command: Command&, positional_index: i64) -> bool {
    for index in positional_index..command._positionals.len {
        let argument = command._arguments[command._positionals[index]];
        if argument.required { return false; }
    }
    true
}

fn record_parsed_option(
    command: Command&,
    index:   i64,
    name:    const u8[:],
    value:   const u8[:],
    kind:    ArgumentKind,
) {
    let link: CommandLink = command;
    parse_state.options.push(ParsedOption {
        link,
        persist_text(name),
        persist_text(value),
        kind,
        index,
    });
}

/// Parse arguments for a command and its selected subcommands.
recursive fn parse_command(
    command: Command&,
    args:    u8[:][:],
    start:   i64,
) -> bool {
    var i = start;
    var positional_index = 0;
    var options_enabled = true;

    while i < args.len {
        let token = args[i];

        if options_enabled && token == "--" {
            options_enabled = false;
            i += 1;
            continue;
        }

        if options_enabled && (token == "--help" || token == "-h") {
            request_help(command);
            return true;
        }

        if options_enabled && token.len > 1 && token[0] == '-' {
            let long_option = token.len > 2 && token[1] == '-';
            var name_start = 1;
            if long_option { name_start = 2; }

            var equals = -1;
            var j = name_start;
            while j < token.len {
                if token[j] == '=' {
                    equals = j;
                    break;
                }
                j += 1;
            }

            var name = token[name_start..];
            if equals >= 0 { name = token[name_start..equals]; }
            let index = find_option_index(command, name);
            if index < 0 {
                return fail(command, "Unknown option: ", token);
            }

            let argument = command._arguments[index];
            if argument.kind == ArgumentKind.flag {
                if equals >= 0 {
                    return fail(command, "Flag does not take a value: ", token);
                }
                record_parsed_option(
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
                record_parsed_option(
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

        if options_enabled {
            let child = find_child(command, token);
            if child && can_select_child(command, positional_index) {
                let link: CommandLink = child;
                parse_state.commands.push(link);
                return parse_command(child, args, i + 1);
            }
        }

        if positional_index >= command._positionals.len {
            return fail(command, "Unexpected argument: ", token);
        }

        let argument_index = command._positionals[positional_index];
        let link: CommandLink = command;
        parse_state.positionals.push(ParsedPositional {
            link,
            positional_index,
            persist_text(token),
            argument_index,
        });
        positional_index += 1;
        i += 1;
    }

    true
}

/// Parse a copied argument list, skipping the process name at index 0.
fn parse_mutable(command: Command&, args: u8[:][:]) -> bool {
    var start = 0;
    if args.len > 0 { start = 1; }
    parse_command(command, args, start)
}

/// Parse process-style arguments (including argv[0]).
fn parse(command: Command&, args) -> bool {
    var text:  u8[>..]    = [];
    var views: u8[:][>..] = [];
    begin_parse();
    let copied = copy_arguments(args, text, views);
    if !parse_mutable(command, copied) {
        return false;
    }
    if !parse_state.help_requested && !validate_parsed_arguments() {
        return false;
    }
    true
}

/*********************/
/* Validation        */
/*********************/

fn is_selected_command(command: Command&) -> bool {
    for selected in parse_state.commands[parse_state.commands_start..] {
        assert(selected);
        if same_command(selected, command) { return true; }
    }
    false
}

fn validate_parsed_arguments() -> bool {
    for parsed in parse_state.options[parse_state.options_start..] {
        let link = parsed.command;
        assert(link);
        if !is_selected_command(link) {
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
            && !valid_argument_value(argument.value_type, parsed.value) {
            return fail(link, "Invalid value for --", argument.name);
        }
    }

    for parsed in parse_state.positionals[parse_state.positionals_start..] {
        let link = parsed.command;
        assert(link);
        if !is_selected_command(link) {
            return fail(link, "Argument recorded for an unselected command");
        }
        if parsed.index < 0 || parsed.index >= link._positionals.len {
            return fail(link, "Positional index outside command schema");
        }
        if parsed.argument < 0 {
            return fail(link, "Positional index outside command schema");
        }
        let argument = link._arguments[parsed.argument];
        if !valid_argument_value(argument.value_type, parsed.value) {
            return fail(link, "Invalid value for positional: ", argument.name);
        }
    }

    for link in parse_state.commands[parse_state.commands_start..] {
        assert(link);
        var seen: bool[>..] = [];
        for i in 0..link._arguments.len {
            seen.push(false);
        }
        for parsed in parse_state.options[parse_state.options_start..] {
            if same_command(parsed.command, link) && parsed.argument >= 0 {
                seen[parsed.argument] = true;
            }
        }
        for parsed in parse_state.positionals[parse_state.positionals_start..] {
            if same_command(parsed.command, link) && parsed.argument >= 0 {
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

fn parse_error() -> const u8[:] {
    parse_state.error_value
}
