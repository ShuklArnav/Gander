/*********************** Namespace `gander` ***********************/

namespace gander;

/**************************/
/* Argument declarations  */
/**************************/

// A pool where declared argument lists live.
var argumentListPool = slice_pool<Argument> {};

// Backing storage for declared argument strings. Lists are built once, so this
// is append-only.
var argumentTextStorage: u8[>..] = [];

fn persistArgumentText(value: const u8[:]) -> const u8[:] {
    let start = argumentTextStorage.len;
    argumentTextStorage.append(value);
    argumentTextStorage[start..]
}

fn argumentTypeName<T>() -> const u8[:] {
    const if same<T, const u8[:]> { return "text"; }
    else const if same<T, bool> { return "bool"; }
    else const if same<T, i64> { return "i64"; }
    else { return "custom"; }
}

fn makeArgument<T>(
    name:       const u8[:],
    kind:       ArgumentKind,
    value:      T,
    hasDefault: bool,
    desc:       const u8[:] = "",
) -> Argument {
    var defaultText: const u8[:] = "";
    const if same<T, const u8[:]> { defaultText = value; }
    else {
        // Defaults are stored as text and converted again when the handler
        // reads the value. Persist immediately so the slice stays valid after
        // the temporary `str` buffer dies.
        if hasDefault { defaultText = persistArgumentText(str(value)); }
    }
    Argument {
        name,
        desc,
        kind,
        argumentTypeName<T>(),
        defaultText,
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

// Build an argument list from declarations. Declaration order is preserved and
// also defines positional order. Names are checked for duplicates, and the text
// is copied into pooled storage so the list stays valid.
fn arguments(args: Argument[:]) -> Argument[:] {
    for i in 0..args.len {
        for j in 0..i {
            if args[i].name == args[j].name {
                print("argument names must be unique");
                assert(false)
            }
        }
    }

    let items = argumentListPool.alloc_slice(args.len);
    for i in 0..args.len {
        let input = args[i];
        let name = persistArgumentText(input.name);
        let desc = persistArgumentText(input.desc);
        let typeName = persistArgumentText(input.typeName);
        let defaultText = persistArgumentText(input.defaultText);
        items[i] = Argument {
            name,
            desc,
            input.kind,
            typeName,
            defaultText,
            input.hasDefault,
            input.required,
        };
    }
    items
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

fn validArgumentValue(argument: Argument, value: const u8[:]) -> bool {
    if argument.typeName == "text" || argument.typeName == "custom" {
        return true;
    }
    if argument.typeName == "bool" {
        return value == "true" || value == "false";
    }
    if argument.typeName == "i64" { return parseInteger(value).valid; }
    false
}

fn defaultValue(argument: Argument) -> ArgumentValue {
    ArgumentValue { argument.defaultText, false }
}

/**********************/
/* Handler accessors  */
/**********************/

// The generic `get<T>` accessor below shadows the standard dictionary `get`
// inside this namespace, so dictionary lookups here are written `::get`.

// Return the recorded text of the argument named `name`.
fn argumentText(values: ArgumentValues&, name: const u8[:]) -> const u8[:] {
    let argument = ::get(values, name);
    if !argument { abort("unknown argument name"); }
    assert(argument);
    argument.text
}

fn booleanValue(text: const u8[:]) -> bool {
    if text == "true" { return true; }
    if text == "false" { return false; }
    abort("invalid boolean argument");
}

fn integerValue(text: const u8[:]) -> i64 {
    let parsed = parseInteger(text);
    if !parsed.valid { abort("invalid integer argument"); }
    parsed.value
}

// Return a parsed argument by name. Built-in types are converted from their
// recorded text; a custom type is converted by a global
// `fn parse(const u8[:]) -> T`.
fn get<T>(values: ArgumentValues&, name: const u8[:]) -> T {
    let text = argumentText(values, name);
    const if same<T, const u8[:]> { return text; }
    else const if same<T, bool> { return booleanValue(text); }
    else const if same<T, i64> { return integerValue(text); }
    else { return ::parse(text); }
}

// Return a parsed argument by name, converting a custom value with `parser`.
// The function value is passed after the named arguments:
// `get<CustomType>(values, "name", parseCustom)`.
fn get<T, F: fn(const u8[:]) -> T>(
    values: ArgumentValues&,
    name:   const u8[:],
) -> T {
    let text = argumentText(values, name);
    const if same<T, const u8[:]> { return text; }
    else const if same<T, bool> { return booleanValue(text); }
    else const if same<T, i64> { return integerValue(text); }
    else { return F(text); }
}

// Whether the argument was explicitly present in the input.
fn isProvided(values: ArgumentValues&, name: const u8[:]) -> bool {
    let argument = ::get(values, name);
    if !argument { abort("unknown argument name"); }
    assert(argument);
    argument.provided
}
