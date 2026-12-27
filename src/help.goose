/*********************** Namespace `gander` ***********************/

namespace gander;

/***************************/
/* Formatting and printing */
/***************************/

fn listNames(out: u8[>..]&, names: const u8[:][:]) {
    for i in 0..names.len {
        if i > 0 { format(out, ", "); }
        format(out, names[i]);
    }
}

// Recursively list all commands and their arguments.
recursive fn list(command: Command, depth: i64, out: u8[>..]&) {
    out.push_n(' ', depth * 4);
    listNames(out, command.names);
    format(out, "    ", command.shortdesc, "\n");
    for child in command._commands {
        assert(child);
        list(child, depth + 1, out);
    }
    for argument in command._arguments {
        out.push_n(' ', (depth + 1) * 4);
        format(
            out,
            "(", getArgumentTypeName(argument.kind), ") ",
        );
        listNames(out, argument.names);
        format(out, "    ", argument.desc, "\n");
    }
}

// Overload `format` for `Command`.
fn format(out: u8[>..]&, command: Command) {
    list(command, 0, out);
}
