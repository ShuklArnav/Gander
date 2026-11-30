/*********************** Namespace `gander` ***********************/

namespace gander;

import dictionary;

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

/// Recursively create sub-`Command`s from a nested enum type.
fn add_commands<T>(command: Command&) {
    command.command<T>();
}

recursive fn command<T>(com: Command&) -> Command& {
    const for <NAME, COMMAND> in variants<T> {
        var command = COMMAND { .. };

        var shortdesc: const u8[:] = "";
        var desc:      const u8[:] = "";
        const for <PROP, _> in fields<COMMAND> {
            const if PROP == "shortdesc" {
                shortdesc = command.shortdesc;
            } else const if PROP == "desc" {
                desc = command.desc;
            }
        }

        let comm .= com.command(NAME, shortdesc, desc);
        const for <PROP, ACCESSOR, TYPE> in fields<COMMAND> {
            const if PROP == "commands" {
                add_commands<TYPE>(comm);
            } const if PROP == "arguments" {
                add_arguments(comm, command);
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
    kind:    CommandMetadataKind,
    name:    const u8[:],
    desc:    const u8[:],
    ordinal: i64,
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

/// Uniform tagged schema entry and its resolved value passed to `exec`
struct Argument {
    const name: u8[:],
    const desc: u8[:],
    kind:          ArgumentKind,
    value_type:    ArgumentType,
    text_value:    const u8[:],
    boolean_value: bool,
    integer_value: i64,
    has_default:   bool,
    required:      bool,
    provided:      bool,
    ordinal:       i64,
}

/// A fixed-size view of a name-keyed dictionary's slots. The dictionary is
/// frozen into pooled storage so schemas can appear before other enum fields.
struct ArgumentSchemaSlot {
    key: const u8[:],
    val: Argument,
    tag: u32,
}

struct ArgumentSchema {
    count: i64                   = 0,
    slots: ArgumentSchemaSlot[:] = [],
}

/// Handler values remain mutable name-keyed dictionaries.
type ArgumentValues = dictionary<const u8[:], Argument>;
type EmptyArguments = ArgumentSchema;

var argument_schema_pool = slice_pool<ArgumentSchemaSlot> {};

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
    ordinal:    i64,
}

/// A pool where all positional metadata lives
var positionals = slice_pool<Positional> {};

var schema_text_storage: u8[>..] = [];

fn persist_schema_text(value: const u8[:]) -> const u8[:] {
    let start = schema_text_storage.len;
    schema_text_storage.append(value);
    schema_text_storage[start..]
}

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

fn make_argument<T>(
    name:        const u8[:],
    kind:        ArgumentKind,
    value:       T,
    has_default: bool,
    desc:        const u8[:] = "",
) -> Argument {
    let value_type = argument_type<T>();
    var text_value: const u8[:] = "";
    var boolean_value = false;
    var integer_value = 0;
    const if same<T, const u8[:]> { text_value = value; }
    else const if same<T, bool> { boolean_value = value; }
    else const if same<T, i64> { integer_value = value; }
    Argument {
        name,
        desc,
        kind,
        value_type,
        text_value,
        boolean_value,
        integer_value,
        has_default,
        !has_default && kind != ArgumentKind.flag,
        false,
        -1,
    }
}

fn positional<T>(
    name: const u8[:],
    desc: const u8[:] = "",
) -> Argument {
    make_argument<T>(name, ArgumentKind.positional, default<T>(), false, desc)
}

fn positional_default<T>(
    name:  const u8[:],
    value: T,
    desc:  const u8[:] = "",
) -> Argument {
    make_argument<T>(name, ArgumentKind.positional, value, true, desc)
}

fn option<T>(
    name: const u8[:],
    desc: const u8[:] = "",
) -> Argument {
    make_argument<T>(name, ArgumentKind.option, default<T>(), false, desc)
}

fn option_default<T>(
    name:  const u8[:],
    value: T,
    desc:  const u8[:] = "",
) -> Argument {
    make_argument<T>(name, ArgumentKind.option, value, true, desc)
}

fn flag(
    name: const u8[:],
    desc: const u8[:] = "",
) -> Argument {
    make_argument<bool>(name, ArgumentKind.flag, false, true, desc)
}

/// Build a name-keyed argument schema, assigning declaration ordinals before
/// the entries are inserted into the unordered dictionary.
fn arguments(specs: Argument[:]) -> ArgumentSchema {
    var dictionary_schema = dictionary<const u8[:], Argument> {};
    dictionary_schema.reserve(specs.len);
    for i in 0..specs.len {
        let input = specs[i];
        let name = persist_schema_text(input.name);
        let desc = persist_schema_text(input.desc);
        let text_value = persist_schema_text(input.text_value);
        var spec = Argument {
            name,
            desc,
            input.kind,
            input.value_type,
            text_value,
            input.boolean_value,
            input.integer_value,
            input.has_default,
            input.required,
            input.provided,
            i,
        };
        if dictionary_schema.contains(spec.name) { abort("argument names must be unique"); }
        dictionary_schema.insert(spec.name, spec);
    }
    let slots = argument_schema_pool.alloc_slice(dictionary_schema.slots.len);
    for i in 0..slots.len {
        let slot = dictionary_schema.slots[i];
        slots[i] = ArgumentSchemaSlot { slot.key, slot.val, slot.tag };
    }
    ArgumentSchema { dictionary_schema.count, slots }
}

fn insert_metadata(
    command: Command&,
    kind:    CommandMetadataKind,
    name:    const u8[:],
    desc:    const u8[:],
    ordinal: i64,
) {
    var index = 0;
    while index < command._metadata.len
        && command._metadata[index].ordinal < ordinal {
        index += 1;
    }
    let old_len = command._metadata.len;
    command._metadata = command_metadata.realloc_slice(command._metadata, old_len + 1);
    var i = old_len;
    while i > index {
        command._metadata[i] = command._metadata[i - 1];
        i -= 1;
    }
    command._metadata[index] = CommandMetadata { kind, name, desc, ordinal };
}

/// Add a tagged argument declaration to a `Command`
fn argument(command: Command&, argument: Argument) {
    let name = persist_schema_text(argument.name);
    let desc = persist_schema_text(argument.desc);
    if argument.kind == ArgumentKind.positional {
        let positional = Positional {
            name,
            desc,
            argument.value_type,
            argument.required,
            argument.ordinal,
        };
        let k = command._positionals.len;
        var index = 0;
        while index < k && command._positionals[index].ordinal < argument.ordinal {
            index += 1;
        }
        command._positionals = positionals.realloc_slice(command._positionals, k + 1);
        var i = k;
        while i > index {
            command._positionals[i] = command._positionals[i - 1];
            i -= 1;
        }
        command._positionals[index] = positional;
        insert_metadata(
            command,
            CommandMetadataKind.positional,
            name,
            desc,
            argument.ordinal,
        );
    } else {
        var option_kind = OptionKind.value;
        if argument.kind == ArgumentKind.flag { option_kind = OptionKind.flag; }
        let option = Option {
            name,
            desc,
            option_kind,
            argument.value_type,
            argument.required,
        };
        let k = command._options.len;
        command._options = options.realloc_slice(command._options, k + 1);
        command._options[k] = option;
        insert_metadata(
            command,
            CommandMetadataKind.option,
            name,
            desc,
            argument.ordinal,
        );
    }
}

fn add_arguments<T>(command: Command&, value: T&) {
    const for <PROP, ACCESSOR> in fields<T> {
        const if PROP == "arguments" {
            for slot in value.ACCESSOR.slots {
                if slot.tag != 0 { argument(command, slot.val); }
            }
        }
    }
}

/*********************** Namespace `gander` ***********************/
