/*********************** Namespace `gander` ***********************/

namespace gander;

/***********************/
/* Argument resolution */
/***********************/

fn fillArgumentEntries(state: ExecState&, session: ParseSession&) {
    for link in session.selected {
        assert(link);
        for i in 0..link._arguments.len {
            let argument = link._arguments[i];
            if argument.required { continue; }
            let key = ArgumentKey { command: link._id, index: i };
            state.arguments.insert(key, argument.defaultText);
            state.sources.insert(key, ArgumentSource.default);
        }
    }

    for parsed in session.values {
        let command = parsed.command;
        guard command else { continue; }
        let index = findArgumentIndex(command, parsed.name);
        if index < 0 { continue; }
        let key = ArgumentKey { command: command._id, index: index };
        state.arguments.insert(key, parsed.text);
        state.sources.insert(key, ArgumentSource.commandline);
    }
}

/***********************/
/* Command dispatch    */
/***********************/

recursive fn dispatchChild<T>(
    _:       T&,
    state:   ExecState&,
    root:    Command&,
    session: ParseSession&,
    index:   i64,
    parent:  ExecContext?,
) {
    dispatch<T>(state, root, session, index, parent);
}

// Dispatch the commands recorded by the parser, in root-to-leaf order.
recursive fn dispatch<T>(
    state:   ExecState&,
    root:    Command&,
    session: ParseSession&,
    index:   i64,
    parent:  ExecContext?,
) {
    guard index < session.selected.len else {
        return;
    }

    let command = session.selected[index];
    assert(command);

    const for <NAME, VARIANT> in variants<T> {
        if command.names[0] == NAME {
            let variant = VARIANT { .. };
            let rootLink:    Command? = root;
            let commandLink: Command? = command;
            let ctx .= state.frames.push(ExecContext {
                root:          rootLink,
                command:       commandLink,
                helpCommand:   session.helpCommand,
                errorCommand:  session.errorCommand,
                parent:        parent,
                arguments:     state.arguments,
                sources:       state.sources,
                error:         session.errorText,
                helpRequested: session.helpRequested,
            });
            exec(variant, ctx);

            if shouldStop() { return; }

            const for <PROP, ACCESSOR> in fields<VARIANT> {
                const if PROP == "commands" {
                    dispatchChild(variant.ACCESSOR, state, root, session, index + 1, ctx);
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

    var state = ExecState { .. };
    fillArgumentEntries(state, session);

    let rootLink: Command? = root;
    let rootContext .= state.frames.push(ExecContext {
        root:          rootLink,
        command:       rootLink,
        helpCommand:   session.helpCommand,
        errorCommand:  session.errorCommand,
        parent:        null,
        arguments:     state.arguments,
        sources:       state.sources,
        error:         session.errorText,
        helpRequested: session.helpRequested,
    });

    // The root callback runs after parsing on every invocation, including
    // parse failures and help requests.
    exec(rootContext);

    if shouldStop() { return; }
    if session.selected.len > 1 {
        dispatch<T>(state, root, session, 1, rootContext);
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
