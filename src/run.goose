/*********************** Namespace `gander` ***********************/

namespace gander;

/***********************/
/* Argument resolution */
/***********************/

fn makeArgumentSet(command: Command&, session: ParseSession&) -> ArgumentSet {
    var parsedValues = dictionary<const u8[:], ParsedValue> {};
    for parsed in session.values {
        if sameCommand(parsed.command, command) {
            parsedValues.insert(parsed.name, parsed);
        }
    }

    var set = ArgumentSet { .. };
    for argument in command._arguments {
        let parsed = get(parsedValues, argument.name);
        if parsed {
            set.values.insert(
                argument.name,
                ArgumentEntry { text: parsed.text, provided: true },
            );
        } else {
            set.values.insert(
                argument.name,
                ArgumentEntry { text: argument.defaultText, provided: false },
            );
        }
    }
    set
}

fn deepestSelected(session: ParseSession&) -> Command? {
    if session.selected.len <= 1 { return null; }
    session.selected[session.selected.len - 1]
}

/***********************/
/* Command dispatch    */
/***********************/

recursive fn dispatchChild<T>(
    _:         T&,
    root:      Command&,
    session:   ParseSession&,
    index:     i64,
    globalSet: ArgumentSet&,
) {
    dispatch<T>(root, session, index, globalSet);
}

// Dispatch the commands recorded by the parser, in root-to-leaf order.
recursive fn dispatch<T>(
    root:      Command&,
    session:   ParseSession&,
    index:     i64,
    globalSet: ArgumentSet&,
) {
    guard index < session.selected.len else {
        return;
    }

    let command = session.selected[index];
    assert(command);

    const for <NAME, VARIANT> in variants<T> {
        if command.name == NAME {
            let variant = VARIANT { .. };
            let local = makeArgumentSet(command, session);
            let rootLink: Command? = root;
            let ctx = ExecContext {
                root:          rootLink,
                command:       deepestSelected(session),
                helpCommand:   session.helpCommand,
                errorCommand:  session.errorCommand,
                local:         copy(local),
                global:        copy(globalSet),
                error:         session.errorText,
                helpRequested: session.helpRequested,
            };
            exec(variant, ctx);

            if shouldStop() { return; }

            const for <PROP, ACCESSOR> in fields<VARIANT> {
                const if PROP == "commands" {
                    dispatchChild(variant.ACCESSOR, root, session, index + 1, globalSet);
                }
            }

            if shouldStop() { return; }
            return;
        }
    }
}

/***********************/
/* Default handlers    */
/***********************/

fn defaultHandleErrors(ctx: ExecContext&) {
    if ctx.error.len == 0 { return; }

    print(ctx.error, "\n");
    if ctx.errorCommand {
        print(ctx.errorCommand);
    } else if ctx.command {
        print(ctx.command);
    } else {
        print(ctx.root);
    }
    stop();
}

fn defaultHandleHelp(ctx: ExecContext&) {
    if !ctx.helpRequested { return; }

    if ctx.helpCommand {
        print(ctx.helpCommand);
    } else if ctx.command {
        print(ctx.command);
    } else {
        print(ctx.root);
    }
    stop();
}

/***********************/
/* Running             */
/***********************/

fn runParsed<T>(root: Command&, source) {
    resetDispatch();

    var session = ParseSession { .. };
    loadArguments(session, source);

    var ok = parseTokens(root, session);
    if ok && !session.helpRequested {
        ok = validateParse(session);
    }
    if !ok && session.errorText.len == 0 {
        setParseError(session, root, "Argument parsing failed");
    }
    rememberParseError(session.errorText);

    let rootLink: Command? = root;
    let globalSet = makeArgumentSet(root, session);
    let rootContext = ExecContext {
        root:          rootLink,
        command:       deepestSelected(session),
        helpCommand:   session.helpCommand,
        errorCommand:  session.errorCommand,
        local:         copy(globalSet),
        global:        copy(globalSet),
        error:         session.errorText,
        helpRequested: session.helpRequested,
    };

    // The root callback runs after parsing on every invocation, including
    // parse failures and help requests.
    exec(rootContext);

    if shouldStop() { return; }
    if session.selected.len > 1 {
        dispatch<T>(root, session, 1, globalSet);
    }
}

// Run using the default parser and process arguments.
fn run<T>(command: Command&) {
    runParsed<T>(command, args());
}

// Run using the default parser and an explicit argument list.
fn run<T>(command: Command&, source) {
    runParsed<T>(command, source);
}
