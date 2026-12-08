/*********************** Namespace `gander` ***********************/

import slice_pool;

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
    command: CommandPtr,
    name:    const u8[:],
    text:    const u8[:],
}

// One parse invocation. The session owns the copied token text, the selected
// command chain, and every recorded value. It is a local value in `run` and
// `parse`, not global state.
root struct ParseSession {
    tokens:        const u8[:][>..] = [],
    selected:      CommandPtr[>..]  = [],
    values:        ParsedValue[>..] = [],
    text:          u8[>..]          = [],
    errorBuffer:   u8[>..]          = [],
    errorText:     const u8[:]      = "",
    errorCommand:  CommandPtr       = null,
    helpRequested: bool             = false,
    helpCommand:   CommandPtr       = null,
}

// The context passed to a `parsing::parser` overload. `index` points at the
// current token and is advanced by the parser.
struct ParserContext {
    session:        ParseSession&,
    command:        Command&,
    index:          i64,
    optionsEnabled: bool,
}

/***************/
/* Exec values */
/***************/

struct ArgumentEntry {
    text:     const u8[:],
    provided: bool,
}

// Name-keyed values for one namespace. A command and the global namespace each
// have their own `ArgumentSet`; the public accessors are `getArg` and
// `isProvided`.
struct ArgumentSet {
    values: dictionary<const u8[:], ArgumentEntry> = dictionary<const u8[:], ArgumentEntry> {},
}

// The context passed to the root callback and to command callbacks. `local`
// holds the current callback's command values; `global` always holds the root
// command's values.
root struct ExecContext {
    root:          CommandPtr,
    command:       CommandPtr  = null,
    helpCommand:   CommandPtr  = null,
    errorCommand:  CommandPtr  = null,
    local:         ArgumentSet = ArgumentSet { .. },
    global:        ArgumentSet = ArgumentSet { .. },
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
    let link: CommandPtr = ctx.command;
    ctx.session.values.push(ParsedValue { command: link, name: name, text: value });
}

// Parser-generated text needs stable backing storage that outlives the parser.
// `recordComposed` copies a built value into a pooled buffer and records it.
var composedValueText = slice_pool<u8> {};

fn resetComposedValues() {
    composedValueText.recycle_all();
}

fn recordComposed(ctx: ParserContext&, name: const u8[:], value: const u8[:]) {
    let stored = composedValueText.alloc_slice(value.len);
    for i in value.len { stored[i] = value[i]; }
    ctx.record(name, stored);
}

// Every token from the current index to the end.
fn remaining(ctx: ParserContext&) -> const u8[:][:] {
    ctx.session.tokens[ctx.index..]
}

fn fail(ctx: ParserContext&, message: const u8[:]) {
    setParseError(ctx.session, ctx.command, message);
}

fn fail(ctx: ParserContext&, message: const u8[:], detail: const u8[:]) {
    setParseError(ctx.session, ctx.command, message, detail);
}

fn requestHelp(ctx: ParserContext&) {
    ctx.session.helpRequested = true;
    let link: CommandPtr = ctx.command;
    ctx.session.helpCommand .= link;
}

/*******************/
/* Value accessors */
/*******************/

fn text(set: ArgumentSet&, name: const u8[:]) -> const u8[:] {
    let value = get(set.values, name);
    if !value { abort("unknown argument name"); }
    assert(value);
    value.text
}

// Return a parsed argument by name. A `validation::parse` overload for `T`
// does the conversion.
fn getArg<T>(set: ArgumentSet&, name: const u8[:]) -> T {
    getArg<T>(set, name, validation::parse)
}

// Return a parsed argument by name, converting a custom value with `parser`.
fn getArg<T, F: fn(const u8[:], T) -> T>(
    set:  ArgumentSet&,
    name: const u8[:],
) -> T {
    F(set.text(name), default<T>())
}

// Whether the argument was explicitly present in the input.
fn isProvided(set: ArgumentSet&, name: const u8[:]) -> bool {
    let value = get(set.values, name);
    if !value { abort("unknown argument name"); }
    assert(value);
    value.provided
}

// Read a value from the current command's namespace.
fn getArg<T>(ctx: ExecContext&, name: const u8[:]) -> T {
    getArg<T>(ctx.local, name)
}

fn getArg<T, F: fn(const u8[:], T) -> T>(
    ctx:  ExecContext&,
    name: const u8[:],
) -> T {
    getArg<T>(ctx.local, name, F)
}

fn isProvided(ctx: ExecContext&, name: const u8[:]) -> bool {
    isProvided(ctx.local, name)
}

// Read a value from the root/global namespace.
fn getGlobal<T>(ctx: ExecContext&, name: const u8[:]) -> T {
    getArg<T>(ctx.global, name)
}

fn getGlobal<T, F: fn(const u8[:], T) -> T>(
    ctx:  ExecContext&,
    name: const u8[:],
) -> T {
    getArg<T>(ctx.global, name, F)
}

fn isGlobalProvided(ctx: ExecContext&, name: const u8[:]) -> bool {
    isProvided(ctx.global, name)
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
