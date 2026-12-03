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

enum ArgumentType {
    text,
    boolean,
    integer,
    custom, // recorded text converted by a parser in the handler
}

// A single argument declaration. The strings in a schema are persisted in
// `schemaTextStorage` and stay valid for the lifetime of the program.
struct Argument {
    const name: u8[:],
    const desc: u8[:],
    kind:           ArgumentKind,
    valueType:      ArgumentType,
    textDefault:    const u8[:],
    booleanDefault: bool,
    integerDefault: i64,
    hasDefault:     bool,
    required:       bool,
}

// A fixed-size view of a command's argument declarations, in declaration
// order. `count` is the number of live entries.
struct ArgumentSchema {
    count: i64         = 0,
    items: Argument[:] = [],
}

// A resolved argument value passed to command handlers. This is deliberately
// smaller than `Argument`: handlers only need the type, the value, and
// whether the user supplied it.
struct ArgumentValue {
    valueType: ArgumentType,
    text:      const u8[:],
    boolean:   bool,
    integer:   i64,
    provided:  bool,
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
