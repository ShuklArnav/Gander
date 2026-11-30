/*********************** Namespace `gander` ***********************/

namespace gander;

/***************************** The `Commmand` Interface *****************************/

/******************/
/* `Command` Type */
/******************/

/// Internal representation of commands
struct Command {
    name:         const u8[:],
    shortdesc:    const u8[:],
    desc:         const u8[:],
    _commands:    CommandLink[:],
    _positionals: Positional[:],
    _options:     Option[:],
    _metadata:    CommandMetadata[:],
}

/// Reference to elements in `commandpool`
type CommandLink = Command&<u32 in commandpool.items>?;
/// A pool where new `Command`s are allocated
var commandpool = slot_pool<Command> {};
/// A pool where all `Command`s live
var commands = slice_pool<CommandLink> {};
/// A pool where all command metadata lives in declaration order
var command_metadata = slice_pool<CommandMetadata> {};

/// Create a new `Command`
fn make(
    name:      const u8[:],
    shortdesc: const u8[:],
    desc:      const u8[:],
) -> Command& {
    commandpool.alloc_ref(Command {
        name:         name,
        shortdesc:    shortdesc,
        desc:         desc,
        _commands:    commands.alloc_slice(0),
        _positionals: positionals.alloc_slice(0),
        _options:     options.alloc_slice(0),
        _metadata:    command_metadata.alloc_slice(0),
    })
}

/**********************/
/* The Root `Command` */
/**********************/

/// Create the root `Command`
fn CLI(
    name: const u8[:],
    desc: const u8[:] = "",
) -> Command& {
    make(name, "", desc)
}

/// Create the root `Command` from an enum type
fn CLI<T>(
    name: const u8[:],
    desc: const u8[:] = "",
) -> Command& {
    CLI(name, desc).command<T>()
}

/**********************/
/* The Sub-`Command`s */
/**********************/

/// Add a sub-`Command` to a `Command`
fn command(
    command:   Command&,
    name:      const u8[:],
    shortdesc: const u8[:] = "",
    desc:      const u8[:] = "",
) -> Command& {
    let c .= make(name, shortdesc, desc);
    let k = command._commands.len;
    command._commands = commands.realloc_slice(command._commands, k + 1);
    command._commands[k] .= c;
    c
}

/// Recursively create a sub-`Command` from an
/// enum type to a `Command`
recursive fn command<T>(com: Command&) -> Command& {
    const for <NAME, COMMAND> in variants<T> {
        let command = COMMAND { .. };

        let shortdesc: const u8[:];
        let desc:      const u8[:];
        const for <PROP, _> in fields<COMMAND> {
            const if PROP == "shortdesc" {
                shortdesc = command.shortdesc;
            } else const if PROP == "desc" {
                desc = command.desc;
            }
        }

        let comm .= com.command(NAME, shortdesc, desc);
        const for <PROP, _, TYPE> in fields<COMMAND> {
            const if PROP == "commands" {
                comm.command<TYPE>();
            } const if PROP == "arguments" {
                const for <ARG_NAME, ARG_ACCESSOR> in fields<TYPE> {
                    comm.argument(command.arguments.ARG_ACCESSOR);
                }
            }
        }
    }

    com
}

/***************************/
/* Formatting and Printing */
/***************************/

/// Recursively list all commands
/// and print them
recursive fn list(command: gander::Command, depth: i64, out: u8[>..]&) {
    for i in depth { format(out, "    "); }
    format(out, command.name, "    ", command.shortdesc, "\n");
    for i in command._commands {
        assert(i);
        list(i, depth + 1, out);
    }
    for metadata in command._metadata {
        for i in depth + 1 { format(out, "    "); }
        if metadata.kind == CommandMetadataKind.positional {
            let name: u8[>..] = metadata.name;
            name.to_upper();
            format(out, name, "    ", metadata.desc, "\n");
        } else {
            format(out, "--", metadata.name, "    ", metadata.desc, "\n");
        }
    }
}

/// Overload print(Command)
/// and print(Command&)
fn format(out: u8[>..]&, command: gander::Command) {
    var buf: u8[>..] = [];
    list(command, 0, buf);
    format(out, buf);
}

/***************************** The `Commmand` Interface *****************************/

/*************************** The `Positional` Interface ***************************/

enum CommandMetadataKind {
    option,
    positional,
}

/// Metadata in declaration order for help output
struct CommandMetadata {
    kind: CommandMetadataKind,
    name: const u8[:],
    desc: const u8[:],
}

enum ArgumentKind {
    positional,
    option,
    flag,
}

enum ArgumentType {
    text,
    boolean,
    integer,
}

enum OptionKind {
    flag,
    value,
}

/// Typed command argument declaration and its value passed to `exec`
struct Argument<T> {
    const name: u8[:],
    const desc: u8[:],
    kind:        ArgumentKind,
    value:       T,
    has_default: bool,
    provided:    bool,
}

struct EmptyArguments {}

fn argument_type<T>() -> ArgumentType {
    const if same<T, const u8[:]> { return ArgumentType.text; }
    else const if same<T, bool> { return ArgumentType.boolean; }
    else const if same<T, i64> { return ArgumentType.integer; }
    else { abort("argument values support const u8[:], bool, and i64"); }
}

/// Metadata used by the parser for positional arguments
struct Positional {
    const name: u8[:],
    const desc: u8[:],
    value_type: ArgumentType,
    required:   bool,
}

/// A pool where all positional metadata lives
var positionals = slice_pool<Positional> {};

/// Metadata used by the parser for options and flags
struct Option {
    const name: u8[:],
    const desc: u8[:],
    kind:       OptionKind,
    value_type: ArgumentType,
    required:   bool,
}

/// A pool where all option metadata lives
var options = slice_pool<Option> {};

fn positional<T>(
    name: const u8[:],
    desc: const u8[:] = "",
) -> Argument<T> {
    argument_type<T>();
    Argument<T> {
        name,
        desc,
        ArgumentKind.positional,
        default<T>(),
        false,
        false,
    }
}

fn positional_default<T>(
    name:  const u8[:],
    value: T,
    desc:  const u8[:] = "",
) -> Argument<T> {
    argument_type<T>();
    Argument<T> {
        name,
        desc,
        ArgumentKind.positional,
        value,
        true,
        false,
    }
}

fn option<T>(
    name: const u8[:],
    desc: const u8[:] = "",
) -> Argument<T> {
    argument_type<T>();
    Argument<T> {
        name,
        desc,
        ArgumentKind.option,
        default<T>(),
        false,
        false,
    }
}

fn option_default<T>(
    name:  const u8[:],
    value: T,
    desc:  const u8[:] = "",
) -> Argument<T> {
    argument_type<T>();
    Argument<T> {
        name,
        desc,
        ArgumentKind.option,
        value,
        true,
        false,
    }
}

fn flag(
    name: const u8[:],
    desc: const u8[:] = "",
) -> Argument<bool> {
    Argument<bool> {
        name,
        desc,
        ArgumentKind.flag,
        false,
        true,
        false,
    }
}

/// Add a typed argument declaration to a `Command`
fn argument<T>(command: Command&, argument: Argument<T>) -> Command& {
    if argument.kind == ArgumentKind.positional {
        let positional = Positional {
            argument.name,
            argument.desc,
            argument_type<T>(),
            !argument.has_default,
        };
        let k = command._positionals.len;
        command._positionals = positionals.realloc_slice(command._positionals, k + 1);
        command._positionals[k] = positional;
        let m = command._metadata.len;
        command._metadata = command_metadata.realloc_slice(command._metadata, m + 1);
        command._metadata[m] = CommandMetadata {
            CommandMetadataKind.positional,
            argument.name,
            argument.desc,
        };
    } else {
        var option_kind = OptionKind.value;
        if argument.kind == ArgumentKind.flag { option_kind = OptionKind.flag; }
        let option = Option {
            argument.name,
            argument.desc,
            option_kind,
            argument_type<T>(),
            !argument.has_default && argument.kind != ArgumentKind.flag,
        };
        let k = command._options.len;
        command._options = options.realloc_slice(command._options, k + 1);
        command._options[k] = option;
        let m = command._metadata.len;
        command._metadata = command_metadata.realloc_slice(command._metadata, m + 1);
        command._metadata[m] = CommandMetadata {
            CommandMetadataKind.option,
            argument.name,
            argument.desc,
        };
    }
    command
}

/*********************** Namespace `gander` ***********************/
