/*********************** Namespace `gander` ***********************/

namespace gander;

/**************************/
/* Argument declarations  */
/**************************/

// A pool where declared argument lists live.
var argumentListPool = slice_pool<Argument> {};

// A pool where declared argument and command name lists live.
var nameListPool = slice_pool<const u8[:]> {};

// Backing storage for declared argument and command strings. Declarations are
// built once, so this is append-only.
var argumentTextStorage: u8[>..] = [];

fn persistText(value: const u8[:]) -> const u8[:] {
    if value == "" { return ""; }
    let start = argumentTextStorage.len;
    argumentTextStorage.append(value);
    argumentTextStorage[start..]
}

fn persistNames(names: const u8[:][:]) -> const u8[:][:] {
    let stored = nameListPool.alloc_slice(names.len);
    for i in 0..names.len {
        stored[i] = persistText(names[i]);
    }
    stored
}

// True when `name` appears in a command or argument name list.
fn hasName(names: const u8[:][:], name: const u8[:]) -> bool {
    for candidate in names {
        if candidate == name { return true; }
    }
    false
}

// Match a bare name against a token name without a value suffix. One-character
// names use the short form `-x`; longer names use the long form `--name`.
fn nameMatchesTokenName(name: const u8[:], tokenName: const u8[:]) -> bool {
    if name.len == 0 { return false; }
    if name.len == 1 {
        return tokenName.len == 2 &&
            tokenName[0] == '-' &&
            tokenName[1] == name[0];
    }
    if tokenName.len != name.len + 2 { return false; }
    if tokenName[0] != '-' || tokenName[1] != '-' { return false; }
    tokenName[2..] == name
}

fn namesMatchTokenName(names: const u8[:][:], tokenName: const u8[:]) -> bool {
    for name in names {
        if nameMatchesTokenName(name, tokenName) { return true; }
    }
    false
}

// Return the name portion of an option token, before any `=`.
fn tokenNameBeforeEquals(token: const u8[:]) -> const u8[:] {
    let equals = token.position('=');
    if equals < 0 { return token; }
    token[..equals]
}

// Built-in named parsers declare bare names. Reject spellings that would be
// unreachable or conflict with the core help tokens.
fn validateNamedArgumentNames(names: const u8[:][:]) {
    if names.len == 0 { abort("argument must have at least one name"); }
    var seen = dictionary<const u8[:], bool> {};
    for name in names {
        if name.len == 0 { abort("argument names must not be empty"); }
        if name[0] == '-' {
            abort("argument names must not start with '-'");
        }
        if name == "h" || name == "help" {
            abort("argument name is reserved");
        }
        if !seen.insert(name, true) {
            abort("argument names must be unique");
        }
    }
}

// Build a required argument. Each argument file supplies the parser variant
// that belongs to its syntax.
fn makeRequiredArgument<T>(
    names: const u8[:][:],
    kind:  parsing::parsers,
    desc:  const u8[:] = "",
) -> Argument {
    let storedNames = persistNames(names);
    Argument {
        storedNames,
        desc,
        "",
        true,
        kind,
    }
}

// Build an argument with a default. Defaults are stored as text and converted
// again when the handler reads the value.
fn makeDefaultArgument<T>(
    names: const u8[:][:],
    kind:  parsing::parsers,
    value: T,
    desc:  const u8[:] = "",
) -> Argument {
    let storedNames = persistNames(names);
    Argument {
        storedNames,
        desc,
        persistText(validation::repr(value)),
        false,
        kind,
    }
}

// Copy parser payload text into persistent storage so declarations do not
// borrow caller-owned text.
fn persistParserKind(kind: parsing::parsers) -> parsing::parsers {
    match kind {
        const for <NAME, VARIANT> in variants<parsing::parsers> {
            VARIANT value => VARIANT {
                const for <PROP, ACCESSOR, TYPE> in fields<VARIANT> {
                    const if same<TYPE, const u8[:]> {
                        ACCESSOR: persistText(value.ACCESSOR),
                    } else {
                        ACCESSOR: value.ACCESSOR,
                    },
                },
            },
        },
    }
}

// Build an argument list from declarations. Declaration order is preserved and
// also defines positional order. Names are checked for duplicates, and the text
// is copied into pooled storage so the list stays valid.
fn arguments(args: Argument[:]) -> Argument[:] {
    var seen = dictionary<const u8[:], bool> {};
    let items = argumentListPool.alloc_slice(args.len);
    for i in 0..args.len {
        let input = args[i];
        if input.names.len == 0 {
            abort("argument must have at least one name");
        }
        for name in input.names {
            if name.len == 0 { abort("argument names must not be empty"); }
            if name[0] == '-' {
                abort("argument names must not start with '-'");
            }
            if !seen.insert(name, true) {
                abort("argument names must be unique");
            }
        }
        let names = persistNames(input.names);
        let desc = persistText(input.desc);
        let defaultText = persistText(input.defaultText);
        let kind = persistParserKind(input.kind);
        items[i] = Argument {
            names,
            desc,
            defaultText,
            input.required,
            kind,
        };
    }
    items
}
