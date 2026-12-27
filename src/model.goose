/*********************** Namespace `gander` ***********************/

namespace gander;

/******************/
/* Argument model */
/******************/

// A single argument declaration. `kind` is a user-defined parser variant.
// `defaultText` is the rendered default, used when `required` is false.
struct Argument {
    const names:       const u8[:][:],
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
// `_arguments` is the declaration-order list, including both positional and
// non-positional arguments.
struct Command {
    names:      const u8[:][:],
    shortdesc:  const u8[:],
    desc:       const u8[:],
    _id:        i64,
    _commands:  CommandLink?[:],
    _arguments: Argument[:],
}

// Compact pool-relative reference to a command. Reads are anchored at
// `commandpool.items`, so a link remains valid when copied out of its holder.
type CommandLink = Command&<u32 in commandpool.items>;

// A pool where new `Command`s are allocated.
var commandpool = slot_pool<Command> {};
// A pool where all child-command slices live.
var commands = slice_pool<CommandLink?> {};
// A pool where all command argument slices live.
var argumentPool = slice_pool<Argument> {};

fn sameCommand(a: CommandLink?, b: CommandLink?) -> bool {
    if a && b { return a == b; }
    false
}
