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
        items[i] = Argument {
            name,
            desc,
            defaultText,
            input.required,
            input.kind,
        };
    }
    items
}
