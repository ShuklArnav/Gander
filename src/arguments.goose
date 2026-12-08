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

fn argumentTypeName(_: const u8[:]) -> const u8[:] { return "text"; }
fn argumentTypeName(_: bool) -> const u8[:] { return "bool"; }
fn argumentTypeName(_: i64) -> const u8[:] { return "i64"; }
fn argumentTypeName<T>(_: T) -> const u8[:] { return "custom"; }

fn argumentTypeValid(argumentType: const u8[:], value: const u8[:]) -> bool {
    if argumentType == "bool" { return value == "true" || value == "false"; }
    if argumentType == "i64" { return parseInteger(value).valid; }
    true
}

// Build a required argument. Each argument file supplies the parser variant
// and role that belong to its syntax.
fn makeRequiredArgument<T>(
    name: const u8[:],
    kind: parsing::parsers,
    role: ArgumentRole,
    desc: const u8[:] = "",
    meta: const u8[:] = "",
) -> Argument {
    Argument {
        name,
        desc,
        kind,
        role,
        meta,
        argumentTypeName(default<T>()),
        "",
        true,
    }
}

// Build an argument with a default. Defaults are stored as text and converted
// again when the handler reads the value.
fn makeDefaultArgument<T>(
    name:  const u8[:],
    kind:  parsing::parsers,
    role:  ArgumentRole,
    value: T,
    desc:  const u8[:] = "",
    meta:  const u8[:] = "",
) -> Argument {
    Argument {
        name,
        desc,
        kind,
        role,
        meta,
        argumentTypeName(default<T>()),
        persistArgumentText(validation::repr(value)),
        false,
    }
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
        let meta = persistArgumentText(input.meta);
        let typeName = persistArgumentText(input.typeName);
        let defaultText = persistArgumentText(input.defaultText);
        items[i] = Argument {
            name,
            desc,
            input.kind,
            input.role,
            meta,
            typeName,
            defaultText,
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
    argumentTypeValid(argument.typeName, value)
}
