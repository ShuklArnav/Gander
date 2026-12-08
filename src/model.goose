/*********************** Namespace `gander` ***********************/

namespace gander;

/******************/
/* Argument model */
/******************/

// How the parser core treats an argument. Syntax roles such as flag and value
// option live in `parsing::parsers`; this role only says whether the argument
// is positional or named, which the core needs for precedence and help.
enum ArgumentRole {
    positional,
    named,
}

// A single argument declaration. `kind` is a user-defined parser variant.
// `meta` carries text metadata that belongs to the parser variant, such as a
// sentinel marker or a custom prefix. `typeName` is the declared value category
// ("text", "bool", "i64", or "custom"), used to validate recorded input.
// `defaultText` is the rendered default, used when `required` is false.
struct Argument {
    const name: u8[:],
    const desc: u8[:],
    kind:        parsing::parsers,
    role:        ArgumentRole,
    meta:        const u8[:],
    typeName:    const u8[:],
    defaultText: const u8[:],
    required:    bool,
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
    _commands:    CommandLink[:],
    _arguments:   Argument[:],
    _positionals: i64[:],
    _options:     i64[:],
}

// Reference to a command.
type CommandRef = Command&;
// Compact reference stored inside a command's child list.
type CommandLink = Command&<u32 in commandpool.items>?;
// Runtime reference used by parse sessions and contexts.
type CommandPtr = Command&?;

// A pool where new `Command`s are allocated.
var commandpool = slot_pool<Command> {};
// A pool where all child-command slices live.
var commands = slice_pool<CommandLink> {};
// A pool where all command argument slices live.
var argumentPool = slice_pool<Argument> {};
// A pool where positional and named index slices live.
var indexPool = slice_pool<i64> {};

fn sameCommand(a: CommandPtr, b: CommandPtr) -> bool {
    if a && b { return a == b; }
    false
}
