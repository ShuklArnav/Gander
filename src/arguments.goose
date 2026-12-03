/*********************** Namespace `gander` ***********************/

namespace gander;

/**************************/
/* Argument declarations  */
/**************************/

// A pool where argument schemas live.
var argumentSchemaPool = slice_pool<Argument> {};

// Backing storage for schema strings. Schemas are built once, so this is
// append-only.
var schemaTextStorage: u8[>..] = [];

fn persistSchemaText(value: const u8[:]) -> const u8[:] {
    let start = schemaTextStorage.len;
    schemaTextStorage.append(value);
    schemaTextStorage[start..]
}

fn argumentType<T>() -> ArgumentType {
    const if same<T, const u8[:]> { return ArgumentType.text; }
    else const if same<T, bool> { return ArgumentType.boolean; }
    else const if same<T, i64> { return ArgumentType.integer; }
    else { return ArgumentType.custom; }
}

fn makeArgument<T>(
    name:       const u8[:],
    kind:       ArgumentKind,
    value:      T,
    hasDefault: bool,
    desc:       const u8[:] = "",
) -> Argument {
    let valueType = argumentType<T>();
    var textDefault: const u8[:] = "";
    var booleanDefault = false;
    var integerDefault: i64 = 0;
    const if same<T, const u8[:]> { textDefault = value; }
    else const if same<T, bool> { booleanDefault = value; }
    else const if same<T, i64> { integerDefault = value; }
    else {
        // Custom defaults are stored as text and converted again by the
        // handler's parser. Persist immediately so the slice stays valid after
        // the temporary `str` buffer dies.
        if hasDefault { textDefault = persistSchemaText(str(value)); }
    }
    Argument {
        name,
        desc,
        kind,
        valueType,
        textDefault,
        booleanDefault,
        integerDefault,
        hasDefault,
        !hasDefault && kind != ArgumentKind.flag,
    }
}

// Declare a required positional argument.
fn positional<T>(
    name: const u8[:],
    desc: const u8[:] = "",
) -> Argument {
    makeArgument<T>(name, ArgumentKind.positional, default<T>(), false, desc)
}

// Declare a positional argument whose value defaults when omitted.
//
// A `const u8[:]` default is passed with the three-argument form so it is not
// confused with a description: `positional<const u8[:]>("name", value, desc)`.
fn positional<T>(
    name:  const u8[:],
    value: T,
    desc:  const u8[:] = "",
) -> Argument {
    makeArgument<T>(name, ArgumentKind.positional, value, true, desc)
}

// Declare a required value option.
fn option<T>(
    name: const u8[:],
    desc: const u8[:] = "",
) -> Argument {
    makeArgument<T>(name, ArgumentKind.option, default<T>(), false, desc)
}

// Declare a value option with a default.
//
// A `const u8[:]` default is passed with the three-argument form so it is not
// confused with a description: `option<const u8[:]>("name", value, desc)`.
fn option<T>(
    name:  const u8[:],
    value: T,
    desc:  const u8[:] = "",
) -> Argument {
    makeArgument<T>(name, ArgumentKind.option, value, true, desc)
}

fn flag(
    name: const u8[:],
    desc: const u8[:] = "",
) -> Argument {
    makeArgument<bool>(name, ArgumentKind.flag, false, true, desc)
}

// Build a fixed-size argument schema from declarations. Declaration order is
// preserved and also defines positional order.
fn arguments(specs: Argument[:]) -> ArgumentSchema {
    for i in 0..specs.len {
        for j in 0..i {
            if specs[i].name == specs[j].name {
                abort("argument names must be unique");
            }
        }
    }

    let items = argumentSchemaPool.alloc_slice(specs.len);
    for i in 0..specs.len {
        let input = specs[i];
        let name = persistSchemaText(input.name);
        let desc = persistSchemaText(input.desc);
        let textDefault = persistSchemaText(input.textDefault);
        items[i] = Argument {
            name,
            desc,
            input.kind,
            input.valueType,
            textDefault,
            input.booleanDefault,
            input.integerDefault,
            input.hasDefault,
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

fn parseInteger(value: const u8[:]) -> ParsedInteger {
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
    let multiplicationMinimum = minimum / 10;
    var result: i64 = 0;
    while index < value.len {
        let character = value[index];
        if character < '0' || character > '9' {
            return ParsedInteger { false, 0 };
        }
        let digit = (character - '0') as i64;
        if result < multiplicationMinimum {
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

fn validArgumentValue(kind: ArgumentType, value: const u8[:]) -> bool {
    if kind == ArgumentType.text { return true; }
    if kind == ArgumentType.custom { return true; }
    if kind == ArgumentType.boolean { return value == "true" || value == "false"; }
    parseInteger(value).valid
}

fn defaultValue(argument: Argument) -> ArgumentValue {
    ArgumentValue {
        argument.valueType,
        argument.textDefault,
        argument.booleanDefault,
        argument.integerDefault,
        false,
    }
}

/**********************/
/* Handler accessors  */
/**********************/

// The generic `get<T>` accessor below shadows the standard dictionary `get`
// inside this namespace, so dictionary lookups here are written `::get`.

// Return a parsed text argument by name.
fn getText(values: ArgumentValues&, name: const u8[:]) -> const u8[:] {
    let argument = ::get(values, name);
    if !argument { abort("unknown argument name"); }
    assert(argument);
    if argument.valueType != ArgumentType.text {
        abort("argument is not text");
    }
    argument.text
}

// Return a parsed boolean argument by name.
fn getBoolean(values: ArgumentValues&, name: const u8[:]) -> bool {
    let argument = ::get(values, name);
    if !argument { abort("unknown argument name"); }
    assert(argument);
    if argument.valueType != ArgumentType.boolean {
        abort("argument is not boolean");
    }
    argument.boolean
}

// Return a parsed integer argument by name.
fn getInteger(values: ArgumentValues&, name: const u8[:]) -> i64 {
    let argument = ::get(values, name);
    if !argument { abort("unknown argument name"); }
    assert(argument);
    if argument.valueType != ArgumentType.integer {
        abort("argument is not integer");
    }
    argument.integer
}

// Return the recorded text of a custom argument by name.
fn getCustomText(values: ArgumentValues&, name: const u8[:]) -> const u8[:] {
    let argument = ::get(values, name);
    if !argument { abort("unknown argument name"); }
    assert(argument);
    if argument.valueType != ArgumentType.custom {
        abort("argument is not custom");
    }
    argument.text
}

// Return a parsed argument by name. Built-in types are read directly; a custom
// type is converted from its recorded text by a global
// `fn parse(const u8[:]) -> T`.
fn get<T>(values: ArgumentValues&, name: const u8[:]) -> T {
    const if same<T, const u8[:]> { return getText(values, name); }
    else const if same<T, bool> { return getBoolean(values, name); }
    else const if same<T, i64> { return getInteger(values, name); }
    else { return ::parse(getCustomText(values, name)); }
}

// Return a parsed argument by name, converting a custom value with `parser`.
// The function value is passed after the named arguments:
// `get<CustomType>(values, "name", parseCustom)`.
fn get<T, F: fn(const u8[:]) -> T>(
    values: ArgumentValues&,
    name:   const u8[:],
) -> T {
    const if same<T, const u8[:]> { return getText(values, name); }
    else const if same<T, bool> { return getBoolean(values, name); }
    else const if same<T, i64> { return getInteger(values, name); }
    else { return F(getCustomText(values, name)); }
}

// Whether the argument was explicitly present in the input.
fn isProvided(values: ArgumentValues&, name: const u8[:]) -> bool {
    let argument = ::get(values, name);
    if !argument { abort("unknown argument name"); }
    assert(argument);
    argument.provided
}
