/*********************** Namespace `gander` ***********************/

namespace gander;

/***************************/
/* Formatting and printing */
/***************************/

/// Recursively list all commands and their arguments.
recursive fn list(command: Command, depth: i64, out: u8[>..]&) {
    for i in depth { format(out, "    "); }
    format(out, command.name, "    ", command.shortdesc, "\n");
    for child in command._commands {
        assert(child);
        list(child, depth + 1, out);
    }
    for argument in command._arguments {
        for i in depth + 1 { format(out, "    "); }
        if argument.kind == ArgumentKind.positional {
            let name: u8[>..] = argument.name;
            name.to_upper();
            format(out, name, "    ", argument.desc, "\n");
        } else {
            format(out, "--", argument.name, "    ", argument.desc, "\n");
        }
    }
}

/// Overload `format` for `Command`.
fn format(out: u8[>..]&, command: Command) {
    var buf: u8[>..] = [];
    list(command, 0, buf);
    format(out, buf);
}
