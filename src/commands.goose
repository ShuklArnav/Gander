/*********************** Namespace `gander` ***********************/

namespace gander;

/******************/
/* Command pools  */
/******************/

fn validateCommandNames(names: const u8[:][:]) {
    if names.len == 0 { abort("command must have at least one name"); }
    var seen = dictionary<const u8[:], bool> {};
    for name in names {
        if name.len == 0 { abort("command names must not be empty"); }
        if name[0] == '-' {
            abort("command names must not start with '-'");
        }
        if !seen.insert(name, true) {
            abort("command names must be unique");
        }
    }
}

// Create a new `Command`.
fn make(
    names:     const u8[:][:],
    shortdesc: const u8[:],
    desc:      const u8[:],
) -> Command& {
    validateCommandNames(names);
    let storedNames = persistNames(names);
    commandpool.alloc_ref(Command {
        names:      storedNames,
        shortdesc:  shortdesc,
        desc:       desc,
        _id:        commandpool.items.len,
        _commands:  commands.alloc_slice(0),
        _arguments: argumentPool.alloc_slice(0),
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
    let root .= make([name], "", desc);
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
    command:   CommandLink,
    name:      const u8[:],
    shortdesc: const u8[:]    = "",
    desc:      const u8[:]    = "",
    aliases:   const u8[:][:] = [],
) -> Command& {
    var names: const u8[:][>..] = [];
    names.push(name);
    names.append(aliases);
    let child .= make(names[..], shortdesc, desc);
    appendCommand(commandpool.items[command._id], child);
    child
}

fn appendCommand(command: Command&, child: Command&) {
    for existing in command._commands {
        assert(existing);
        for name in child.names {
            if hasName(existing.names, name) {
                abort("command names must be unique");
            }
        }
    }
    let index = command._commands.len;
    command._commands = commands.realloc_slice(command._commands, index + 1);
    command._commands[index] .= child;
}

// Recursively create sub-`Command`s from a nested enum type. The value
// carries the nested enum type so no third `fields` binding is needed.
fn addCommands<T>(command: CommandLink, _: T&) {
    command.command<T>();
}

recursive fn command<T>(com: CommandLink) -> Command& {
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

        var names: const u8[:][>..] = [];
        names.push(NAME);
        const for <PROP, ACCESSOR> in fields<VARIANT> {
            const if PROP == "aliases" {
                names.append(variant.ACCESSOR);
            }
        }
        let child .= make(names[..], shortdesc, desc);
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

fn addArguments(command: CommandLink, args: Argument[:]) {
    var seen = dictionary<const u8[:], bool> {};
    for existing in command._arguments {
        for name in existing.names {
            seen.insert(name, true);
        }
    }

    for argument in args {
        for name in argument.names {
            if !seen.insert(name, true) {
                abort("argument names must be unique");
            }
        }
    }

    let firstArgument = command._arguments.len;
    command._arguments = argumentPool.realloc_slice(
        command._arguments,
        firstArgument + args.len,
    );

    for i in 0..args.len {
        command._arguments[firstArgument + i] = args[i];
    }
}
