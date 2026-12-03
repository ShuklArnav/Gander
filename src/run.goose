/*********************** Namespace `gander` ***********************/

namespace gander;

/***********************/
/* Argument resolution */
/***********************/

fn makeArguments(command: Command&, schema: ArgumentSchema) -> ArgumentValues {
    var values: ArgumentValues = dictionary<const u8[:], ArgumentValue> {};
    values.reserve(schema.count);

    var parsedValues = dictionary<i64, const u8[:]> {};
    parsedValues.reserve(schema.count);
    for parsed in parseState.options[parseState.optionsStart..] {
        if sameCommand(parsed.command, command) && parsed.argument >= 0 {
            parsedValues.insert(parsed.argument, parsed.value);
        }
    }
    for parsed in parseState.positionals[parseState.positionalsStart..] {
        if sameCommand(parsed.command, command) && parsed.argument >= 0 {
            parsedValues.insert(parsed.argument, parsed.value);
        }
    }

    for index in 0..schema.items.len {
        let argument = schema.items[index];
        var value = defaultValue(argument);
        let parsed = ::get(parsedValues, index);
        if parsed {
            assert(parsed);
            value.provided = true;
            if argument.kind == ArgumentKind.flag {
                value.boolean = true;
            } else if argument.valueType == ArgumentType.text {
                value.text = parsed;
            } else if argument.valueType == ArgumentType.boolean {
                value.boolean = parsed == "true";
            } else if argument.valueType == ArgumentType.integer {
                value.integer = parseInteger(parsed).value;
            } else if argument.valueType == ArgumentType.custom {
                value.text = parsed;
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

// Continue dispatch into a nested command enum. The value's type names the
// nested enum, so the two-binding `fields` expansion can infer it.
recursive fn dispatchChild<T>(_: T&, index: i64) {
    dispatch<T>(index);
}

// Dispatch the commands recorded by the parser.
recursive fn dispatch<T>(index: i64) {
    guard index < parseState.commands.len - parseState.commandsStart else {
        return;
    }
    let command = parseState.commands[parseState.commandsStart + index];
    assert(command);

    const for <NAME, VARIANT> in variants<T> {
        if command.name == NAME {
            let variant = VARIANT { .. };
            let arguments = makeArguments(command, variant.arguments);
            exec(variant, copy(arguments));
            const for <PROP, ACCESSOR> in fields<VARIANT> {
                const if PROP == "commands" {
                    dispatchChild(variant.ACCESSOR, index + 1);
                }
            }
            return;
        }
    }
}

/***********************/
/* Running             */
/***********************/

fn showParseFailure(command: Command&) {
    print(parseState.errorValue, "\n");
    if parseState.errorCommand {
        print(parseState.errorCommand);
    } else {
        print(command);
    }
}

fn showHelp(command: Command&) {
    if parseState.helpCommand {
        print(parseState.helpCommand);
    } else {
        print(command);
    }
}

fn runParsed<T, F: fn(Command&, u8[:][:]) -> bool>(
    command: Command&,
    args,
) {
    // The root callback runs for every invocation, including `--help` and
    // parse errors. It takes a generic argument and no command type.
    exec(0);

    var text:  u8[>..]    = [];
    var views: u8[:][>..] = [];
    beginParse();
    let copied = copyArguments(args, text, views);

    if !F(command, copied) {
        if parseState.errorValue.len == 0 {
            setParseError("Argument parsing failed");
        }
        showParseFailure(command);
        return;
    }
    if !parseState.helpRequested && !validateParsedArguments() {
        showParseFailure(command);
        return;
    }
    if parseState.helpRequested {
        showHelp(command);
        return;
    }

    dispatch<T>(0);
}

// Run using the default parser and process arguments.
fn run<T>(command: Command&) {
    runParsed<T>(command, args(), parseMutable);
}

// Run using the default parser and an explicit argument list.
fn run<T>(command: Command&, args) {
    runParsed<T>(command, args, parseMutable);
}

// Run using a custom parser and process arguments.
fn run<T, F: fn(Command&, u8[:][:]) -> bool>(command: Command&) {
    runParsed<T>(command, args(), F);
}

// Run using a custom parser and an explicit argument list.
fn run<T, F: fn(Command&, u8[:][:]) -> bool>(command: Command&, args) {
    runParsed<T>(command, args, F);
}
