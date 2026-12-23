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
    if value == "" { return ""; }
    let start = argumentTextStorage.len;
    argumentTextStorage.append(value);
    argumentTextStorage[start..]
}

// Build a required argument. Each argument file supplies the parser variant
// that belongs to its syntax.
fn makeRequiredArgument<T>(
    name: const u8[:],
    kind: parsing::parsers,
    desc: const u8[:] = "",
) -> Argument {
    Argument {
        name,
        desc,
        "",
        true,
        kind,
    }
}

// Build an argument with a default. Defaults are stored as text and converted
// again when the handler reads the value.
fn makeDefaultArgument<T>(
    name:  const u8[:],
    kind:  parsing::parsers,
    value: T,
    desc:  const u8[:] = "",
) -> Argument {
    Argument {
        name,
        desc,
        persistArgumentText(validation::repr(value)),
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
                        ACCESSOR: persistArgumentText(value.ACCESSOR),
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
        if !seen.insert(input.name, true) {
            print("argument names must be unique");
            assert(false)
        }
        let name = persistArgumentText(input.name);
        let desc = persistArgumentText(input.desc);
        let defaultText = persistArgumentText(input.defaultText);
        let kind = persistParserKind(input.kind);
        items[i] = Argument {
            name,
            desc,
            defaultText,
            input.required,
            kind,
        };
    }
    items
}
