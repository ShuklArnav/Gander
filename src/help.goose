/*********************** Namespace `gander` ***********************/

namespace gander;

/***************************/
/* Formatting and printing */
/***************************/

// Recursively list all commands and their arguments.
recursive fn list(command: Command, depth: i64, out: u8[>..]&) {
    out.push_n(' ', depth * 4);
    format(out, command.name, "    ", command.shortdesc, "\n");
    for child in command._commands {
        assert(child);
        list(child, depth + 1, out);
    }
    for argument in command._arguments {
        out.push_n(' ', (depth + 1) * 4);
        if argument.kind == parsing::parsers.positional {
            let name: u8[>..] = argument.name;
            name.to_upper();
            format(out, name, "    ", argument.desc, "\n");
        } else {
            format(out, "--", argument.name, "    ", argument.desc, "\n");
        }
    }
}

// Overload `format` for `Command`.
fn format(out: u8[>..]&, command: Command) {
    list(command, 0, out);
}
