/*********************** Namespace `gander` ***********************/

namespace gander;

/******************/
/* Parser results */
/******************/

enum ParserResult {
    noMatch,
    matched,
    failed,
    help,
}

/*****************/
/* Parse session */
/*****************/

struct ParsedValue {
    command: CommandLink?,
    name:    const u8[:],
    text:    const u8[:],
}

// One parse invocation. The session owns the copied token text, the selected
// command chain, and every recorded value. It is a local value in `run` and
// `parse`, not global state.
root struct ParseSession {
    tokens:        const u8[:][>..]  = [],
    selected:      CommandLink?[>..] = [],
    values:        ParsedValue[>..]  = [],
    text:          u8[>..]           = [],
    errorBuffer:   u8[>..]           = [],
    errorText:     const u8[:]       = "",
    errorCommand:  CommandLink?      = null,
    helpRequested: bool              = false,
    helpCommand:   CommandLink?      = null,
}

// The context passed to a `parsing::parser` overload. `index` points at the
// current token and is advanced by the parser. `command` is a pool-relative
// link to the active command; structural changes must go through `record`,
// `fail`, or `requestHelp`.
struct ParserContext {
    session: ParseSession&,
    command: CommandLink?,
    index:   i64,
}

/***************/
/* Exec values */
/***************/

// Where a resolved argument value came from.
enum ArgumentSource {
    unset,
    commandline,
    default,
}

// Key for one declared argument within a command. Command ids are unique for
// the lifetime of a CLI; argument indices follow declaration order.
struct ArgumentKey {
    command: i64,
    index:   i64,
}

fn hash(key: ArgumentKey) -> u64 {
    hash_combine(::hash(key.command), ::hash(key.index))
}

// Invocation-owned storage for every selected command's arguments and
// sources. Context frames hold fixed-size views into this state so the
// recursive dispatcher can keep parent references alive without copying maps.
root struct ExecState {
    frames:    ExecContext[>..]                        = [],
    arguments: dictionary<ArgumentKey, const u8[:]>    = dictionary<ArgumentKey, const u8[:]> {},
    sources:   dictionary<ArgumentKey, ArgumentSource> = dictionary<ArgumentKey, ArgumentSource> {},
}

// The context passed to the root callback and to command callbacks. Each frame
// describes one command in the selected chain; `parent` walks toward the root,
// and `findRoot` reaches the root frame. Command fields are `CommandLink?`s so
// they remain anchored at `commandpool.items` when read from the frame.
struct ExecContext {
    root:          CommandLink?,
    command:       CommandLink? = null,
    helpCommand:   CommandLink? = null,
    errorCommand:  CommandLink? = null,
    parent:        ExecContext? = null,
    arguments:     dictionary<ArgumentKey, const u8[:]>&,
    sources:       dictionary<ArgumentKey, ArgumentSource>&,
    error:         const u8[:] = "",
    helpRequested: bool        = false,
}

/*********************/
/* Parser operations */
/*********************/

fn token(ctx: ParserContext&) -> const u8[:] {
    ctx.session.tokens[ctx.index]
}

fn has(ctx: ParserContext&, offset: i64) -> bool {
    ctx.index + offset < ctx.session.tokens.len
}

fn peek(ctx: ParserContext&, offset: i64) -> const u8[:] {
    ctx.session.tokens[ctx.index + offset]
}

fn advance(ctx: ParserContext&, count: i64 = 1) {
    ctx.index += count;
}

fn record(ctx: ParserContext&, name: const u8[:], value: const u8[:]) {
    ctx.session.values.push(ParsedValue {
        command: ctx.command,
        name:    name,
        text:    value,
    });
}

fn fail(ctx: ParserContext&, message: const u8[:]) {
    let command = ctx.command;
    assert(command);
    setParseError(ctx.session, command, message);
}

fn fail(ctx: ParserContext&, message: const u8[:], detail: const u8[:]) {
    let command = ctx.command;
    assert(command);
    setParseError(ctx.session, command, message, detail);
}

fn requestHelp(ctx: ParserContext&) {
    ctx.session.helpRequested = true;
    ctx.session.helpCommand .= ctx.command;
}

/*******************/
/* Value accessors */
/*******************/

// A holder whose `..` constructor yields the default value for any `T`,
// including non-fixed types that `default<T>()` rejects. Its field supplies
// the type witness conversion functions take.
struct ArgumentDefault<T> {
    value: T,
}

// Return a parsed argument by name from this command frame. A
// `validation::parse` overload for `T` does the conversion and reports whether
// the text is valid. Unknown names and invalid conversions both return false.
fn getArg<T>(ctx: ExecContext&, name: const u8[:]) -> T, bool {
    return getArg<T>(ctx, name, validation::parse)
}

// Return a parsed argument by name, converting a custom value with `F`.
fn getArg<T, F>(
    ctx:  ExecContext&,
    name: const u8[:],
) -> T, bool {
    let command = ctx.command;
    if !command {
        let value, ok = F("", ArgumentDefault<T> { .. }.value);
        return value, false;
    }
    let index = findArgumentIndex(command, name);
    if index < 0 {
        let value, ok = F("", ArgumentDefault<T> { .. }.value);
        return value, false;
    }
    let value = get(ctx.arguments, ArgumentKey { command._id, index });
    guard value else {
        let value, ok = F("", ArgumentDefault<T> { .. }.value);
        return value, false;
    }
    return F(value, ArgumentDefault<T> { .. }.value)
}

// Report where the argument value for this command frame came from. An
// unknown name reports `unset`.
fn getSource(ctx: ExecContext&, name: const u8[:]) -> ArgumentSource {
    let command = ctx.command;
    guard command else { return ArgumentSource.unset; }
    let index = findArgumentIndex(command, name);
    if index < 0 { return ArgumentSource.unset; }
    let source = get(ctx.sources, ArgumentKey { command._id, index });
    guard source else { return ArgumentSource.unset; }
    return source;
}

// Walk parent frames to the root context.
fn findRoot(ctx: ExecContext&) -> ExecContext& {
    var current .= ctx;
    loop {
        let parent = current.parent;
        if !parent { return current; }
        current .= parent;
    }
}

/**********************/
/* Dispatch lifecycle */
/**********************/

// Set before the root callback runs and checked after every callback. Gander
// never sets this implicitly; a handler or one of Gander's default handlers
// calls `stop`.
var dispatchStopped = false;

fn resetDispatch() {
    dispatchStopped = false;
}

// Stop command callbacks for this invocation.
fn stop() {
    dispatchStopped = true;
}

fn shouldStop() -> bool {
    dispatchStopped
}

// End the process. Callbacks use `gander::exit` when they want process exit;
// returning from a callback never exits on its own.
fn exit(code: i64) {
    ::exit(code)
}
