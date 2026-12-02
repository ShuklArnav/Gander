/*********************** Namespace `gander` ***********************/

namespace gander;

/***********************/
/* Argument resolution */
/***********************/

fn make_arguments(command: Command&, schema: ArgumentSchema) -> ArgumentValues {
    var values: ArgumentValues = dictionary<const u8[:], ArgumentValue> {};
    values.reserve(schema.count);

    var parsed_values = dictionary<i64, const u8[:]> {};
    parsed_values.reserve(schema.count);
    for parsed in parse_state.options[parse_state.options_start..] {
        if same_command(parsed.command, command) && parsed.argument >= 0 {
            parsed_values.insert(parsed.argument, parsed.value);
        }
    }
    for parsed in parse_state.positionals[parse_state.positionals_start..] {
        if same_command(parsed.command, command) && parsed.argument >= 0 {
            parsed_values.insert(parsed.argument, parsed.value);
        }
    }

    for index in 0..schema.items.len {
        let argument = schema.items[index];
        var value = default_value(argument);
        let parsed = parsed_values.get(index);
        if parsed {
            assert(parsed);
            value.provided = true;
            if argument.kind == ArgumentKind.flag {
                value.boolean = true;
            } else if argument.value_type == ArgumentType.text {
                value.text = parsed;
            } else if argument.value_type == ArgumentType.boolean {
                value.boolean = parsed == "true";
            } else if argument.value_type == ArgumentType.integer {
                value.integer = parse_integer(parsed).value;
            } else {
                abort("unsupported argument type");
            }
        }
        values.insert(argument.name, value);
    }
    values
}

/***********************/
/* Command dispatch    */
/***********************/

/// Continue dispatch into a nested command enum. The value's type names the
/// nested enum, so the two-binding `fields` expansion can infer it.
recursive fn dispatch_child<T>(_: T&, index: i64) {
    dispatch<T>(index);
}

/// Dispatch the commands recorded by the parser.
recursive fn dispatch<T>(index: i64) {
    guard index < parse_state.commands.len - parse_state.commands_start else {
        return;
    }
    let command = parse_state.commands[parse_state.commands_start + index];
    assert(command);

    const for <NAME, VARIANT> in variants<T> {
        if command.name == NAME {
            let variant = VARIANT { .. };
            let arguments = make_arguments(command, variant.arguments);
            exec(variant, copy(arguments));
            const for <PROP, ACCESSOR> in fields<VARIANT> {
                const if PROP == "commands" {
                    dispatch_child(variant.ACCESSOR, index + 1);
                }
            }
            return;
        }
    }
}

/***********************/
/* Running             */
/***********************/

fn show_parse_failure(command: Command&) {
    print(parse_state.error_value, "\n");
    if parse_state.error_command {
        print(parse_state.error_command);
    } else {
        print(command);
    }
}

fn show_help(command: Command&) {
    if parse_state.help_command {
        print(parse_state.help_command);
    } else {
        print(command);
    }
}

fn run_parsed<T, F: fn(Command&, u8[:][:]) -> bool>(
    command: Command&,
    args,
) {
    // The root callback runs for every invocation, including `--help` and
    // parse errors. It takes a generic argument and no command type.
    exec(0);

    var text:  u8[>..]    = [];
    var views: u8[:][>..] = [];
    begin_parse();
    let copied = copy_arguments(args, text, views);

    if !F(command, copied) {
        if parse_state.error_value.len == 0 {
            set_parse_error("Argument parsing failed");
        }
        show_parse_failure(command);
        return;
    }
    if !parse_state.help_requested && !validate_parsed_arguments() {
        show_parse_failure(command);
        return;
    }
    if parse_state.help_requested {
        show_help(command);
        return;
    }

    dispatch<T>(0);
}

/// Run using the default parser and process arguments.
fn run<T>(command: Command&) {
    run_parsed<T>(command, args(), parse_mutable);
}

/// Run using the default parser and an explicit argument list.
fn run<T>(command: Command&, args) {
    run_parsed<T>(command, args, parse_mutable);
}

/// Run using a custom parser and process arguments.
fn run<T, F: fn(Command&, u8[:][:]) -> bool>(command: Command&) {
    run_parsed<T>(command, args(), F);
}

/// Run using a custom parser and an explicit argument list.
fn run<T, F: fn(Command&, u8[:][:]) -> bool>(command: Command&, args) {
    run_parsed<T>(command, args, F);
}
