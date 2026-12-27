/*********************** Namespace `gander` ***********************/

namespace gander;

/***********************/
/* Argument resolution */
/***********************/

// Copy text into the append-only runtime arena and return its stable span.
fn appendRuntimeText(text: const u8[:]) -> TextSpan {
    let span = TextSpan { start: runtime.text.len, len: text.len };
    if text.len != 0 {
        runtime.text.append(text);
    }
    span
}

fn runtimeTextAt(span: TextSpan) -> const u8[:] {
    runtime.text[span.start..span.start + span.len]
}

fn fillArgumentEntries(invocation: i64, session: ParseSession&) {
    for link in session.selected {
        assert(link);
        for &argument, i in link._arguments {
            if argument.required { continue; }
            let key = ArgumentKey {
                invocation: invocation,
                command:    link._id,
                index:      i,
            };
            runtime.arguments.insert(key, appendRuntimeText(argument.defaultText));
            runtime.sources.insert(key, ArgumentSource.default);
        }
    }

    for parsed in session.values {
        let command = parsed.command;
        guard command else { continue; }
        let index = findArgumentIndex(command, parsed.name);
        if index < 0 { continue; }
        let key = ArgumentKey {
            invocation: invocation,
            command:    command._id,
            index:      index,
        };
        runtime.arguments.insert(key, appendRuntimeText(parsed.text));
        runtime.sources.insert(key, ArgumentSource.commandline);
    }
}

/***********************/
/* Invocation setup    */
/***********************/

// Parse into a block-scoped session and copy everything dispatch needs into
// the runtime. The session ends before callbacks can re-enter dispatch.
fn prepareInvocation(root: CommandLink, source: const u8[:][:]) -> i64 {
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

    let start = runtime.selectedStorage.len;
    for link in session.selected {
        runtime.selectedStorage.push(link);
    }
    let selected = runtime.selectedStorage[start..];
    let errorText = runtimeTextAt(appendRuntimeText(session.errorText));
    let invocation = runtime.invocations.len;

    runtime.invocations.push(Invocation {
        root:          root,
        selected:      selected,
        helpCommand:   session.helpCommand,
        errorCommand:  session.errorCommand,
        error:         errorText,
        helpRequested: session.helpRequested,
        stopped:       false,
    });
    fillArgumentEntries(invocation, session);
    invocation
}

// Append a context frame for the active invocation and return its frame index.
// Frames are append-only, so parent references and callback contexts stay valid
// when a nested invocation appends its own frames.
fn pushContext(command: CommandLink, parentIndex: i64) -> i64 {
    let inv = runtime.invocations[runtime.activeInvocation];
    var parent: ExecContext? = null;
    if parentIndex >= 0 {
        parent .= runtime.frames[parentIndex];
    }
    let rootLink:    CommandLink? .= inv.root;
    let commandLink: CommandLink? .= command;
    let frameIndex = runtime.frames.len;
    runtime.frames.push(ExecContext {
        _invocation:   runtime.activeInvocation,
        root:          rootLink,
        command:       commandLink,
        helpCommand:   inv.helpCommand,
        errorCommand:  inv.errorCommand,
        parent:        parent,
        error:         inv.error,
        helpRequested: inv.helpRequested,
    });
    frameIndex
}

// Invocations are strictly nested, so cleanup happens in LIFO order. Remove
// the finished invocation's argument entries; its id is never reused.
fn finishInvocation(invocation: i64) {
    let inv = runtime.invocations[invocation];
    for link in inv.selected {
        assert(link);
        for i in 0..link._arguments.len {
            let key = ArgumentKey {
                invocation: invocation,
                command:    link._id,
                index:      i,
            };
            runtime.arguments.remove(key);
            runtime.sources.remove(key);
        }
    }
}

/***********************/
/* Command dispatch    */
/***********************/

recursive fn dispatchChild<T>(
    _:           T&,
    index:       i64,
    parentIndex: i64,
) {
    dispatch<T>(index, parentIndex);
}

// Dispatch the commands recorded by the parser, in root-to-leaf order.
recursive fn dispatch<T>(
    index:       i64,
    parentIndex: i64,
) {
    let inv = runtime.invocations[runtime.activeInvocation];
    let selected = inv.selected;
    guard index < selected.len else {
        return;
    }

    let command = selected[index];
    assert(command);

    const for <NAME, VARIANT> in variants<T> {
        if command.names[0] == NAME {
            let variant = VARIANT { .. };
            let frameIndex = pushContext(command, parentIndex);
            let ctx .= runtime.frames[frameIndex];
            exec(variant, ctx);

            if shouldStop() { return; }

            const for <PROP, ACCESSOR> in fields<VARIANT> {
                const if PROP == "commands" {
                    dispatchChild(
                        variant.ACCESSOR,
                        index + 1,
                        frameIndex,
                    );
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

// Copy the process arguments into runtime-owned storage and return a stable
// slice. This keeps the possibly resizable `args()` temporary out of `run`,
// which may be part of the recursive dispatch cycle.
fn currentProcessArguments() -> const u8[:][:] {
    let start = runtime.processArgs.len;
    for token in args() {
        runtime.processArgs.push(token);
    }
    runtime.processArgs[start..]
}

// Execute one synchronous invocation. Nested calls re-enter this function,
// appending their invocation and context frames above the caller's. The active
// invocation index and stop flag are restored when the nested invocation
// finishes, so a nested `stop()` cannot affect its caller.
recursive fn runInvocation<T>(root: CommandLink, source: const u8[:][:]) {
    let previousActive = runtime.activeInvocation;
    let invocation = prepareInvocation(root, source);
    runtime.activeInvocation = invocation;

    let rootFrame = pushContext(root, -1);
    let rootContext .= runtime.frames[rootFrame];

    // The root callback runs after parsing on every invocation, including
    // parse failures and help requests.
    exec(rootContext);

    if !shouldStop() {
        if runtime.invocations[invocation].selected.len > 1 {
            dispatch<T>(1, rootFrame);
        }
    }

    finishInvocation(invocation);
    runtime.activeInvocation = previousActive;
}

// Run using the default parser and process arguments.
recursive fn run<T>(command: CommandLink) {
    let source = currentProcessArguments();
    runInvocation<T>(command, source);
}

// Run using the default parser and an explicit argument list.
recursive fn run<T>(command: CommandLink, source: const u8[:][:]) {
    runInvocation<T>(command, source);
}
