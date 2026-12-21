/*********************** Namespace `gander` ***********************/

namespace gander;

/******************/
/* Argument model */
/******************/

// A single argument declaration. `kind` is a user-defined parser variant.
// `defaultText` is the rendered default, used when `required` is false.
struct Argument {
    const name:        u8[:],
    const desc:        u8[:],
    const defaultText: u8[:],
    required: bool,
    kind:     parsing::parsers,
}

/*****************/
/* Command model */
/*****************/

// Internal representation of a command.
//
// `_arguments` is the declaration-order list. `_positionals` and `_options`
// hold indices into `_arguments`, so the parser can look up positional and
// named argument metadata without duplicating it.
struct Command {
    name:         const u8[:],
    shortdesc:    const u8[:],
    desc:         const u8[:],
    _id:          i64,
    _commands:    CommandLink[:],
    _arguments:   Argument[:],
    _positionals: i64[:],
    _options:     i64[:],
}

// Compact reference stored inside a command's child list.
type CommandLink = Command&<u32 in commandpool.items>?;

// A pool where new `Command`s are allocated.
var commandpool = slot_pool<Command> {};
// A pool where all child-command slices live.
var commands = slice_pool<CommandLink> {};
// A pool where all command argument slices live.
var argumentPool = slice_pool<Argument> {};
// A pool where positional and named index slices live.
var indexPool = slice_pool<i64> {};

fn sameCommand(a: Command?, b: Command?) -> bool {
    if a && b { return a == b; }
    false
}
