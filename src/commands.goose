/*********************** Namespace `gander` ***********************/

namespace gander;

/******************/
/* Command pools  */
/******************/

/// Create a new `Command`.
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
        _arguments:   argument_pool.alloc_slice(0),
        _positionals: index_pool.alloc_slice(0),
        _options:     index_pool.alloc_slice(0),
    })
}

/**********************/
/* The Root `Command` */
/**********************/

/// Create the root `Command`.
fn CLI(
    name: const u8[:],
    desc: const u8[:] = "",
) -> Command& {
    make(name, "", desc)
}

/// Create the root `Command` from an enum type.
fn CLI<T>(
    name: const u8[:],
    desc: const u8[:] = "",
) -> Command& {
    CLI(name, desc).command<T>()
}

/**********************/
/* The Sub-`Command`s */
/**********************/

/// Add a sub-`Command` to a `Command`.
fn command(
    command:   Command&,
    name:      const u8[:],
    shortdesc: const u8[:] = "",
    desc:      const u8[:] = "",
) -> Command& {
    let child .= make(name, shortdesc, desc);
    append_command(command, child);
    child
}

fn append_command(command: Command&, child: Command&) {
    let index = command._commands.len;
    command._commands = commands.realloc_slice(command._commands, index + 1);
    command._commands[index] .= child;
}

/// Recursively create sub-`Command`s from a nested enum type. The value
/// carries the nested enum type so no third `fields` binding is needed.
fn add_commands<T>(command: Command&, _: T&) {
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
                add_arguments_schema(child, variant.ACCESSOR);
            } else const if PROP == "commands" {
                add_commands(child, variant.ACCESSOR);
            }
        }
        append_command(com, child);
    }

    com
}

/***************************/
/* Argument attachment     */
/***************************/

fn append_argument(command: Command&, argument: Argument) {
    for existing in command._arguments {
        if existing.name == argument.name {
            abort("argument names must be unique");
        }
    }

    let index = command._arguments.len;
    command._arguments = argument_pool.realloc_slice(command._arguments, index + 1);
    command._arguments[index] = argument;

    if argument.kind == ArgumentKind.positional {
        let positional_index = command._positionals.len;
        command._positionals = index_pool.realloc_slice(
            command._positionals,
            positional_index + 1,
        );
        command._positionals[positional_index] = index;
    } else {
        let option_index = command._options.len;
        command._options = index_pool.realloc_slice(
            command._options,
            option_index + 1,
        );
        command._options[option_index] = index;
    }
}

fn add_arguments_schema(command: Command&, schema: ArgumentSchema) {
    for argument in schema.items {
        append_argument(command, argument);
    }
}
