/*********************** Namespace `gander` ***********************/

namespace gander;

/******************/
/* Parsed values */
/******************/

struct ParsedOption {
    command: CommandLink,
    name:    const u8[:],
    value:   const u8[:],
    kind:    OptionKind,
}

struct ParsedPositional {
    command: CommandLink,
    index:   i64,
    value:   const u8[:],
}

var parsed_options:     ParsedOption[>..]     = [];
var parsed_positionals: ParsedPositional[>..] = [];
var parsed_options_start = 0;
var parsed_positionals_start = 0;
// Backing text stays append-only so returned value/error slices remain valid.
var parsed_text_storage:   u8[>..]          = [];
var argument_text_storage: u8[>..]          = [];
var argument_views:        u8[:][>..]       = [];
var selected_commands:     CommandLink[>..] = [];
var selected_commands_start = 0;
var error_command:         CommandLink;
var help_command:          CommandLink;
var help_requested = false;
var parse_error_storage: u8[>..]     = [];
var parse_error_value:   const u8[:] = "";

fn persist_text(value: const u8[:]) -> const u8[:] {
    let start = parsed_text_storage.len;
    parsed_text_storage.append(value);
    parsed_text_storage[start..]
}

fn copy_arguments(args) -> u8[:][:] {
    let start = argument_views.len;
    for i in 0..args.len {
        let text = args[i];
        let text_start = argument_text_storage.len;
        argument_text_storage.append(text);
        argument_views.push(argument_text_storage[text_start..]);
    }
    argument_views[start..]
}

fn reset_parse_state() {
    parsed_options_start = parsed_options.len;
    parsed_positionals_start = parsed_positionals.len;
    selected_commands_start = selected_commands.len;
    error_command .= null;
    help_command .= null;
    help_requested = false;
    parse_error_value = "";
}

/// Store a selected command for dispatch after parsing succeeds
fn record_command(command: Command&) {
    let link: CommandLink = command;
    selected_commands.push(link);
}

/// Store a parsed option value for a custom parser
fn record_option(
    command: Command&,
    name:    const u8[:],
    value:   const u8[:],
) {
    let link: CommandLink = command;
    parsed_options.push(ParsedOption {
        link,
        persist_text(name),
        persist_text(value),
        OptionKind.value,
    });
}

/// Store a parsed flag for a custom parser
fn record_flag(command: Command&, name: const u8[:]) {
    let link: CommandLink = command;
    parsed_options.push(ParsedOption {
        link,
        persist_text(name),
        "",
        OptionKind.flag,
    });
}

/// Store a parsed positional value for a custom parser
fn record_positional(
    command: Command&,
    index:   i64,
    value:   const u8[:],
) {
    let link: CommandLink = command;
    parsed_positionals.push(ParsedPositional {
        link,
        index,
        persist_text(value),
    });
}

/// Set the error reported by `parse_error`
fn set_parse_error(message: const u8[:]) {
    if parse_error_value.len == 0 {
        let start = parse_error_storage.len;
        parse_error_storage.append(message);
        parse_error_value = parse_error_storage[start..];
    }
}

/// Request help output for a command from a custom parser
fn request_help(command: Command&) {
    help_requested = true;
    help_command .= command;
}

fn fail(command: Command&, message: const u8[:]) -> bool {
    set_parse_error(message);
    error_command .= command;
    false
}

fn fail(
    command: Command&,
    message: const u8[:],
    detail:  const u8[:],
) -> bool {
    if parse_error_value.len == 0 {
        let start = parse_error_storage.len;
        format(parse_error_storage, message, detail);
        parse_error_value = parse_error_storage[start..];
    }
    error_command .= command;
    false
}

/*********************/
/* Default argument parser */
/*********************/

fn option_index(command: Command&, name: const u8[:]) -> i64 {
    for i in 0..command._options.len {
        if command._options[i].name == name { return i; }
    }
    -1
}

struct ParsedValue {
    found: bool,
    value: const u8[:],
}

struct ParsedInteger {
    valid: bool,
    value: i64,
}

fn parse_integer(value: const u8[:]) -> ParsedInteger {
    if value.len == 0 { return ParsedInteger { false, 0 }; }
    var index = 0;
    var negative = false;
    if value[0] == '-' {
        negative = true;
        index = 1;
    }
    if index == value.len { return ParsedInteger { false, 0 }; }

    // Accumulating negatively keeps the minimum i64 value representable.
    let minimum: i64 = -9223372036854775807 - 1;
    let multiplication_minimum = minimum / 10;
    var result: i64 = 0;
    while index < value.len {
        let character = value[index];
        if character < '0' || character > '9' {
            return ParsedInteger { false, 0 };
        }
        let digit = (character - '0') as i64;
        if result < multiplication_minimum {
            return ParsedInteger { false, 0 };
        }
        result *= 10;
        if result < minimum + digit {
            return ParsedInteger { false, 0 };
        }
        result -= digit;
        index += 1;
    }

    if negative { return ParsedInteger { true, result }; }
    if result == minimum { return ParsedInteger { false, 0 }; }
    ParsedInteger { true, -result }
}

fn valid_argument_value(kind: ArgumentType, value: const u8[:]) -> bool {
    if kind == ArgumentType.text { return true; }
    if kind == ArgumentType.boolean { return value == "true" || value == "false"; }
    parse_integer(value).valid
}

fn is_selected_command(command: Command&) -> bool {
    for selected in selected_commands[selected_commands_start..] {
        assert(selected);
        if same_command(selected, command) { return true; }
    }
    false
}

fn validate_parsed_arguments() -> bool {
    for parsed in parsed_options[parsed_options_start..] {
        let link = parsed.command;
        assert(link);
        if !is_selected_command(link) {
            return fail(link, "Argument recorded for an unselected command");
        }
        let index = option_index(link, parsed.name);
        if index < 0 {
            if parsed.kind == OptionKind.flag {
                return fail(link, "Unknown flag: --", parsed.name);
            }
            return fail(link, "Unknown option: --", parsed.name);
        }
        if link._options[index].kind != parsed.kind {
            return fail(link, "Wrong argument kind for --", parsed.name);
        }
    }
    for parsed in parsed_positionals[parsed_positionals_start..] {
        let link = parsed.command;
        assert(link);
        if !is_selected_command(link) {
            return fail(link, "Argument recorded for an unselected command");
        }
        if parsed.index < 0 || parsed.index >= link._positionals.len {
            return fail(link, "Positional index outside command schema");
        }
    }

    for link in selected_commands[selected_commands_start..] {
        assert(link);
        for index in 0..link._positionals.len {
            let positional = link._positionals[index];
            var found = false;
            for parsed in parsed_positionals[parsed_positionals_start..] {
                if same_command(parsed.command, link) && parsed.index == index {
                    found = true;
                    if !valid_argument_value(positional.value_type, parsed.value) {
                        return fail(link, "Invalid value for positional: ", positional.name);
                    }
                }
            }
            if !found && positional.required {
                return fail(link, "Missing positional argument: ", positional.name);
            }
        }
        for option in link._options {
            var found = false;
            for parsed in parsed_options[parsed_options_start..] {
                if same_command(parsed.command, link)
                    && parsed.name == option.name
                    && parsed.kind == option.kind {
                    found = true;
                    if option.kind == OptionKind.value
                        && !valid_argument_value(option.value_type, parsed.value) {
                        return fail(link, "Invalid value for --", option.name);
                    }
                }
            }
            if !found && option.required {
                return fail(link, "Missing required option: --", option.name);
            }
        }
    }
    true
}

fn find_command(command: Command&, name: const u8[:]) -> Command? {
    for child in command._commands {
        assert(child);
        if child.name == name { return child; }
    }
    null
}

fn can_select_child(command: Command&, positional_index: i64) -> bool {
    for index in positional_index..command._positionals.len {
        if command._positionals[index].required { return false; }
    }
    true
}

/// Parse arguments for a command and its selected subcommands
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
            let index = option_index(command, name);
            if index < 0 {
                return fail(command, "Unknown option: ", token);
            }

            let option = command._options[index];
            if option.kind == OptionKind.flag {
                if equals >= 0 {
                    return fail(command, "Flag does not take a value: ", token);
                }
                record_flag(command, option.name);
            } else {
                var value: const u8[:];
                if equals >= 0 {
                    value = token[equals + 1..];
                } else {
                    if i + 1 >= args.len {
                        return fail(command, "Missing value for option: --", option.name);
                    }
                    i += 1;
                    value = args[i];
                }
                record_option(command, option.name, value);
            }

            i += 1;
            continue;
        }

        if options_enabled {
            let child = find_command(command, token);
            if child && can_select_child(command, positional_index) {
                selected_commands.push(child);
                return parse_command(child, args, i + 1);
            }
        }

        if positional_index >= command._positionals.len {
            return fail(command, "Unexpected argument: ", token);
        }

        record_positional(command, positional_index, token);
        positional_index += 1;
        i += 1;
    }

    true
}

/// Parse process-style arguments (including argv[0])
fn parse(
    command: Command&,
    args,
) -> bool {
    parse_mutable(command, copy_arguments(args))
}

fn parse_mutable(
    command: Command&,
    args:    u8[:][:],
) -> bool {
    reset_parse_state();
    var start = 0;
    if args.len > 0 { start = 1; }

    if !parse_command(command, args, start) {
        return false;
    }

    if !help_requested && !validate_parsed_arguments() {
        return false;
    }

    true
}

fn parse_error() -> const u8[:] {
    parse_error_value
}

fn same_command(a: CommandLink, b: CommandLink) -> bool {
    if a && b { return a == b; }
    false
}

/***********************/
/* Command dispatch */
/***********************/

fn find_parsed_argument(
    command: Command&,
    name:    const u8[:],
    kind:    ArgumentKind,
) -> ParsedValue {
    var result = ParsedValue { false, "" };
    if kind == ArgumentKind.positional {
        for i in 0..command._positionals.len {
            if command._positionals[i].name == name {
                for parsed in parsed_positionals[parsed_positionals_start..] {
                    if same_command(parsed.command, command) && parsed.index == i {
                        result = ParsedValue { true, parsed.value };
                    }
                }
            }
        }
    } else {
        var option_kind = OptionKind.value;
        if kind == ArgumentKind.flag { option_kind = OptionKind.flag; }
        for parsed in parsed_options[parsed_options_start..] {
            if same_command(parsed.command, command)
                && parsed.name == name
                && parsed.kind == option_kind {
                result = ParsedValue { true, parsed.value };
            }
        }
    }
    result
}

fn convert_argument<T>(value: const u8[:]) -> T {
    const if same<T, const u8[:]> { return value; }
    else const if same<T, bool> { return value == "true"; }
    else const if same<T, i64> { return parse_integer(value).value; }
    else { abort("argument values support const u8[:], bool, and i64"); }
}

fn resolve_argument(
    command:  Command&,
    argument: Argument,
) -> Argument {
    var resolved = argument;
    let parsed = find_parsed_argument(command, argument.name, argument.kind);
    resolved.provided = parsed.found;
    if parsed.found {
        if argument.kind == ArgumentKind.flag {
            if argument.value_type != ArgumentType.boolean {
                abort("flags must have bool values");
            }
            resolved.boolean_value = true;
        } else {
            if argument.value_type == ArgumentType.text {
                resolved.text_value = parsed.value;
            } else if argument.value_type == ArgumentType.boolean {
                resolved.boolean_value = convert_argument<bool>(parsed.value);
            } else if argument.value_type == ArgumentType.integer {
                resolved.integer_value = convert_argument<i64>(parsed.value);
            } else {
                abort("unsupported argument type");
            }
        }
    }
    resolved
}

fn make_arguments(
    command: Command&,
    schema: ArgumentSchema,
) -> ArgumentValues {
    var values: ArgumentValues = dictionary<const u8[:], Argument> {};
    values.reserve(schema.count);
    for slot in schema.slots {
        if slot.tag != 0 {
            values.insert(slot.key, resolve_argument(command, slot.val));
        }
    }
    values
}

/// Return a parsed text argument by name.
fn get_text(values: ArgumentValues&, name: const u8[:]) -> const u8[:] {
    let argument = values.get(name);
    if !argument { abort("unknown argument name"); }
    assert(argument);
    if argument.value_type != ArgumentType.text {
        abort("argument is not text");
    }
    argument.text_value
}

/// Return a parsed boolean argument by name.
fn get_boolean(values: ArgumentValues&, name: const u8[:]) -> bool {
    let argument = values.get(name);
    if !argument { abort("unknown argument name"); }
    assert(argument);
    if argument.value_type != ArgumentType.boolean {
        abort("argument is not boolean");
    }
    argument.boolean_value
}

/// Return a parsed integer argument by name.
fn get_integer(values: ArgumentValues&, name: const u8[:]) -> i64 {
    let argument = values.get(name);
    if !argument { abort("unknown argument name"); }
    assert(argument);
    if argument.value_type != ArgumentType.integer {
        abort("argument is not integer");
    }
    argument.integer_value
}

/// Whether the argument was explicitly present in the input.
fn is_provided(values: ArgumentValues&, name: const u8[:]) -> bool {
    let argument = values.get(name);
    if !argument { abort("unknown argument name"); }
    assert(argument);
    argument.provided
}

/// A value of the root enum type, for its `exec`
fn root<T>() -> T {
    const for <NAME, VARIANT> in variants<T> {
        return VARIANT { .. };
    }
    abort("cannot run an enum without variants");
}

/// Dispatch the commands recorded by the parser
recursive fn dispatch<T>(index: i64) {
    guard index < selected_commands.len - selected_commands_start else { return; }
    let command = selected_commands[selected_commands_start + index];
    assert(command);
    const for <NAME, VARIANT> in variants<T> {
        if command.name == NAME {
            let variant = VARIANT { .. };
            let arguments = make_arguments(command, variant.arguments);
            exec(VARIANT { .. }, copy(arguments));
            const for <PROP, _, TYPE> in fields<VARIANT> {
                const if PROP == "commands" {
                    dispatch<TYPE>(index + 1);
                }
            }
            return;
        }
    }
}

fn show_parse_failure(command: Command&) {
    print(parse_error_value, "\n");
    if error_command {
        print(error_command);
    } else {
        print(command);
    }
}

fn show_help(command: Command&) {
    if help_command {
        print(help_command);
    } else {
        print(command);
    }
}

fn run_parsed<T, F: fn(Command&, u8[:][:]) -> bool>(
    command: Command&,
    args:    u8[:][:],
) {
    reset_parse_state();
    if !F(command, args) {
        if parse_error_value.len == 0 {
            set_parse_error("Argument parsing failed");
        }
        show_parse_failure(command);
        return;
    }
    if !help_requested && !validate_parsed_arguments() {
        show_parse_failure(command);
        return;
    }
    if help_requested {
        show_help(command);
        return;
    }

    exec(root<T>());
    dispatch<T>(0);
}

/// Run using the default parser and process arguments
fn run<T>(command: Command&) {
    let process_args = args();
    run_parsed<T>(command, copy_arguments(process_args), parse_mutable);
}

/// Run using the default parser and an explicit argument list
fn run<T>(
    command: Command&,
    args,
) {
    run_parsed<T>(command, copy_arguments(args), parse_mutable);
}

/// Run using a custom parser and process arguments
fn run<T, F: fn(Command&, u8[:][:]) -> bool>(
    command: Command&,
) {
    let process_args = args();
    run_parsed<T>(command, copy_arguments(process_args), F);
}

/// Run using a custom parser and an explicit argument list
fn run<T, F: fn(Command&, u8[:][:]) -> bool>(
    command: Command&,
    args,
) {
    run_parsed<T>(command, copy_arguments(args), F);
}

/*********************** Namespace `gander` ***********************/
