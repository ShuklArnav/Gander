/*********************** Namespace `gander` ***********************/

namespace gander;

/******************/
/* Command pools  */
/******************/

// Create a new `Command`.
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
        _arguments:   argumentPool.alloc_slice(0),
        _positionals: indexPool.alloc_slice(0),
        _options:     indexPool.alloc_slice(0),
    })
}

/**********************/
/* The Root `Command` */
/**********************/

// Create the root `Command`. Root arguments are global: they are parsed while
// the root schema is active, before a child command is selected.
fn CLI(
    name:          const u8[:],
    desc:          const u8[:] = "",
    rootArguments: Argument[:] = arguments([]),
) -> Command& {
    let root .= make(name, "", desc);
    addArguments(root, rootArguments);
    root
}

// Create the root `Command` from an enum type.
fn CLI<T>(
    name:          const u8[:],
    desc:          const u8[:] = "",
    rootArguments: Argument[:] = arguments([]),
) -> Command& {
    CLI(name, desc, rootArguments).command<T>()
}

/**********************/
/* The Sub-`Command`s */
/**********************/

// Add a sub-`Command` to a `Command`.
fn command(
    command:   Command&,
    name:      const u8[:],
    shortdesc: const u8[:] = "",
    desc:      const u8[:] = "",
) -> Command& {
    let child .= make(name, shortdesc, desc);
    appendCommand(command, child);
    child
}

fn appendCommand(command: Command&, child: Command&) {
    let index = command._commands.len;
    command._commands = commands.realloc_slice(command._commands, index + 1);
    command._commands[index] .= child;
}

// Recursively create sub-`Command`s from a nested enum type. The value
// carries the nested enum type so no third `fields` binding is needed.
fn addCommands<T>(command: Command&, _: T&) {
    command.command<T>();
}

recursive fn command<T>(com: Command&) -> Command& {
    const for <NAME, VARIANT> in variants<T> {
        var variant = VARIANT { .. };

        var shortdesc: const u8[:] = "";
        var desc:      const u8[:] = "";
        const for <PROP, ACCESSOR> in fields<VARIANT> {
            const if PROP == "shortdesc" {
                shortdesc = variant.ACCESSOR;
            } else const if PROP == "desc" {
                desc = variant.ACCESSOR;
            }
        }

        let child .= make(NAME, shortdesc, desc);
        const for <PROP, ACCESSOR> in fields<VARIANT> {
            const if PROP == "arguments" {
                addArguments(child, variant.ACCESSOR);
            } else const if PROP == "commands" {
                addCommands(child, variant.ACCESSOR);
            }
        }
        appendCommand(com, child);
    }

    com
}

/***************************/
/* Argument attachment     */
/***************************/

fn appendArgument(command: Command&, argument: Argument) {
    for existing in command._arguments {
        if existing.name == argument.name {
            abort("argument names must be unique");
        }
    }

    let index = command._arguments.len;
    command._arguments = argumentPool.realloc_slice(command._arguments, index + 1);
    command._arguments[index] = argument;

    if argument.kind == parsing::parsers.positional {
        let positionalIndex = command._positionals.len;
        command._positionals = indexPool.realloc_slice(
            command._positionals,
            positionalIndex + 1,
        );
        command._positionals[positionalIndex] = index;
    } else {
        let optionIndex = command._options.len;
        command._options = indexPool.realloc_slice(
            command._options,
            optionIndex + 1,
        );
        command._options[optionIndex] = index;
    }
}

fn addArguments(command: Command&, args: Argument[:]) {
    for argument in args {
        appendArgument(command, argument);
    }
}
