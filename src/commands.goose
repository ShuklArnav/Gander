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
        _id:          commandpool.items.len,
        _commands:    commands.alloc_slice(0),
        _arguments:   argumentPool.alloc_slice(0),
        _positionals: indexPool.alloc_slice(0),
        _options:     indexPool.alloc_slice(0),
    })
}

/**********************/
/* The Root `Command` */
/**********************/

// Create the root `Command`. Root arguments are parsed while the root schema
// is active, before a child command is selected. Descendant commands reach
// them through the context parent chain.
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

fn addArguments(command: Command&, args: Argument[:]) {
    var seen = dictionary<const u8[:], bool> {};
    for existing in command._arguments {
        seen.insert(existing.name, true);
    }

    var positionalCount = 0;
    for argument in args {
        if !seen.insert(argument.name, true) {
            abort("argument names must be unique");
        }
        if argument.kind == parsing::parsers.positional {
            positionalCount += 1;
        }
    }

    let firstArgument = command._arguments.len;
    command._arguments = argumentPool.realloc_slice(
        command._arguments,
        firstArgument + args.len,
    );
    let firstPositional = command._positionals.len;
    command._positionals = indexPool.realloc_slice(
        command._positionals,
        firstPositional + positionalCount,
    );
    let firstOption = command._options.len;
    command._options = indexPool.realloc_slice(
        command._options,
        firstOption + args.len - positionalCount,
    );

    var positionalIndex = firstPositional;
    var optionIndex = firstOption;
    for i in 0..args.len {
        let argument = args[i];
        let index = firstArgument + i;
        command._arguments[index] = argument;
        if argument.kind == parsing::parsers.positional {
            command._positionals[positionalIndex] = index;
            positionalIndex += 1;
        } else {
            command._options[optionIndex] = index;
            optionIndex += 1;
        }
    }
}
