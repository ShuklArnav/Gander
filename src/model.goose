/*********************** Namespace `gander` ***********************/

namespace gander;

/******************/
/* Argument model */
/******************/

enum ArgumentKind {
    positional,
    option,
    flag,
}

// A single argument declaration. `typeName` is the declared value category
// ("text", "bool", "i64", or "custom"), used to validate recorded input.
// `defaultText` is the rendered default.
struct Argument {
    const name: u8[:],
    const desc: u8[:],
    kind:        ArgumentKind,
    typeName:    const u8[:],
    defaultText: const u8[:],
    hasDefault:  bool,
    required:    bool,
}

// A fixed-size view of a command's argument declarations, in declaration
// order. `count` is the number of live entries.
struct ArgumentSchema {
    count: i64         = 0,
    items: Argument[:] = [],
}

// A resolved argument value passed to command handlers. Values are stored as
// text; `get<T>` converts them to the declared type.
struct ArgumentValue {
    text:     const u8[:],
    provided: bool,
}

type ArgumentValues = dictionary<const u8[:], ArgumentValue>;

/*****************/
/* Command model */
/*****************/

// Internal representation of a command.
//
// `_arguments` is the declaration-order list. `_positionals` and `_options`
// hold indices into `_arguments`, so the parser can look up positional and
// option metadata without duplicating it.
struct Command {
    name:         const u8[:],
    shortdesc:    const u8[:],
    desc:         const u8[:],
    _commands:    CommandLink[:],
    _arguments:   Argument[:],
    _positionals: i64[:],
    _options:     i64[:],
}

// Reference to an element in `commandpool`.
type CommandLink = Command&<u32 in commandpool.items>?;

// A pool where new `Command`s are allocated.
var commandpool = slot_pool<Command> {};
// A pool where all child-command slices live.
var commands = slice_pool<CommandLink> {};
// A pool where all command argument slices live.
var argumentPool = slice_pool<Argument> {};
// A pool where positional and option index slices live.
var indexPool = slice_pool<i64> {};

fn sameCommand(a: CommandLink, b: CommandLink) -> bool {
    if a && b { return a == b; }
    false
}
