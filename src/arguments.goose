/*********************** Namespace `gander` ***********************/

namespace gander;

/**************************/
/* Argument declarations  */
/**************************/

/// A pool where argument schemas live.
var argument_schema_pool = slice_pool<Argument> {};

/// Backing storage for schema strings. Schemas are built once, so this is
/// append-only.
var schema_text_storage: u8[>..] = [];

fn persist_schema_text(value: const u8[:]) -> const u8[:] {
    let start = schema_text_storage.len;
    schema_text_storage.append(value);
    schema_text_storage[start..]
}

fn argument_type<T>() -> ArgumentType {
    const if same<T, const u8[:]> { return ArgumentType.text; }
    else const if same<T, bool> { return ArgumentType.boolean; }
    else const if same<T, i64> { return ArgumentType.integer; }
    else { abort("argument values support const u8[:], bool, and i64"); }
}

fn make_argument<T>(
    name:        const u8[:],
    kind:        ArgumentKind,
    value:       T,
    has_default: bool,
    desc:        const u8[:] = "",
) -> Argument {
    let value_type = argument_type<T>();
    var text_default: const u8[:] = "";
    var boolean_default = false;
    var integer_default: i64 = 0;
    const if same<T, const u8[:]> { text_default = value; }
    else const if same<T, bool> { boolean_default = value; }
    else const if same<T, i64> { integer_default = value; }
    Argument {
        name,
        desc,
        kind,
        value_type,
        text_default,
        boolean_default,
        integer_default,
        has_default,
        !has_default && kind != ArgumentKind.flag,
    }
}

/// Declare a required positional argument.
fn positional<T>(
    name: const u8[:],
    desc: const u8[:] = "",
) -> Argument {
    make_argument<T>(name, ArgumentKind.positional, default<T>(), false, desc)
}

/// Declare a positional argument whose value defaults when omitted.
///
/// A `const u8[:]` default is passed with the three-argument form so it is not
/// confused with a description: `positional<const u8[:]>("name", value, desc)`.
fn positional<T>(
    name:  const u8[:],
    value: T,
    desc:  const u8[:] = "",
) -> Argument {
    make_argument<T>(name, ArgumentKind.positional, value, true, desc)
}

/// Declare a required value option.
fn option<T>(
    name: const u8[:],
    desc: const u8[:] = "",
) -> Argument {
    make_argument<T>(name, ArgumentKind.option, default<T>(), false, desc)
}

/// Declare a value option with a default.
///
/// A `const u8[:]` default is passed with the three-argument form so it is not
/// confused with a description: `option<const u8[:]>("name", value, desc)`.
fn option<T>(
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

/// Build a fixed-size argument schema from declarations. Declaration order is
/// preserved and also defines positional order.
fn arguments(specs: Argument[:]) -> ArgumentSchema {
    for i in 0..specs.len {
        for j in 0..i {
            if specs[i].name == specs[j].name {
                abort("argument names must be unique");
            }
        }
    }

    let items = argument_schema_pool.alloc_slice(specs.len);
    for i in 0..specs.len {
        let input = specs[i];
        let name = persist_schema_text(input.name);
        let desc = persist_schema_text(input.desc);
        let text_default = persist_schema_text(input.text_default);
        items[i] = Argument {
            name,
            desc,
            input.kind,
            input.value_type,
            text_default,
            input.boolean_default,
            input.integer_default,
            input.has_default,
            input.required,
        };
    }
    ArgumentSchema { specs.len, items }
}

/**********************/
/* Value conversion   */
/**********************/

struct ParsedInteger {
    valid: bool,
    value: i64,
}

fn parse_integer(value: const u8[:]) -> ParsedInteger {
    if value.len == 0 { return ParsedInteger { false, 0 }; }
    var index = 0;
    var negative = false;
    if value[0] == '-' {
        negative = true;
        index = 1;
    }
    if index == value.len { return ParsedInteger { false, 0 }; }

    // Accumulating negatively keeps the minimum i64 value representable.
    let minimum: i64 = -9223372036854775807 - 1;
    let multiplication_minimum = minimum / 10;
    var result: i64 = 0;
    while index < value.len {
        let character = value[index];
        if character < '0' || character > '9' {
            return ParsedInteger { false, 0 };
        }
        let digit = (character - '0') as i64;
        if result < multiplication_minimum {
            return ParsedInteger { false, 0 };
        }
        result *= 10;
        if result < minimum + digit {
            return ParsedInteger { false, 0 };
        }
        result -= digit;
        index += 1;
    }

    if negative { return ParsedInteger { true, result }; }
    if result == minimum { return ParsedInteger { false, 0 }; }
    ParsedInteger { true, -result }
}

fn valid_argument_value(kind: ArgumentType, value: const u8[:]) -> bool {
    if kind == ArgumentType.text { return true; }
    if kind == ArgumentType.boolean { return value == "true" || value == "false"; }
    parse_integer(value).valid
}

fn default_value(argument: Argument) -> ArgumentValue {
    ArgumentValue {
        argument.value_type,
        argument.text_default,
        argument.boolean_default,
        argument.integer_default,
        false,
    }
}

/**********************/
/* Handler accessors  */
/**********************/

/// Return a parsed text argument by name.
fn get_text(values: ArgumentValues&, name: const u8[:]) -> const u8[:] {
    let argument = values.get(name);
    if !argument { abort("unknown argument name"); }
    assert(argument);
    if argument.value_type != ArgumentType.text {
        abort("argument is not text");
    }
    argument.text
}

/// Return a parsed boolean argument by name.
fn get_boolean(values: ArgumentValues&, name: const u8[:]) -> bool {
    let argument = values.get(name);
    if !argument { abort("unknown argument name"); }
    assert(argument);
    if argument.value_type != ArgumentType.boolean {
        abort("argument is not boolean");
    }
    argument.boolean
}

/// Return a parsed integer argument by name.
fn get_integer(values: ArgumentValues&, name: const u8[:]) -> i64 {
    let argument = values.get(name);
    if !argument { abort("unknown argument name"); }
    assert(argument);
    if argument.value_type != ArgumentType.integer {
        abort("argument is not integer");
    }
    argument.integer
}

/// Whether the argument was explicitly present in the input.
fn is_provided(values: ArgumentValues&, name: const u8[:]) -> bool {
    let argument = values.get(name);
    if !argument { abort("unknown argument name"); }
    assert(argument);
    argument.provided
}
