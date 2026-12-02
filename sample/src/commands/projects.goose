enum ProjectCommands {
    list {
        const shortdesc: u8[:] = "List projects",
        const desc:      u8[:] = "Show active projects, with optional owner and archived filters.",
        const arguments: ArgumentSchema = arguments([
            option<const u8[:]>("owner", "", "Only show projects owned by this user"),
            flag("all", "Include archived projects"),
        ]),
    },
    create {
        const shortdesc: u8[:] = "Create a project",
        const desc:      u8[:] = "Create a project record with an optional owner and visibility.",
        const arguments: ArgumentSchema = arguments([
            positional<const u8[:]>("name", "Human-readable project name"),
            option<const u8[:]>("owner", "", "Project owner"),
            option<const u8[:]>("template", "", "Name of a project template"),
            flag("private", "Mark the project as private"),
        ]),
    },
    show {
        const shortdesc: u8[:] = "Show a project",
        const desc:      u8[:] = "Display a project's summary and current status.",
        const arguments: ArgumentSchema = arguments([
            positional<const u8[:]>("project", "Project slug or identifier"),
        ]),
    },
    archive {
        const shortdesc: u8[:] = "Archive a project",
        const desc:      u8[:] = "Preview archiving a project; this sample does not change stored data.",
        const arguments: ArgumentSchema = arguments([
            positional<const u8[:]>("project", "Project slug or identifier"),
            flag("force", "Confirm the archive action"),
        ]),
    },
}

fn exec(_: ProjectCommands.list, args: ArgumentValues) {
    print(
        "List projects: owner=",
        gander::get_text(args, "owner"),
        " include_archived=",
        gander::get_boolean(args, "all"),
    )
}

fn exec(_: ProjectCommands.create, args: ArgumentValues) {
    print(
        "Create project: name=",
        gander::get_text(args, "name"),
        " owner=",
        gander::get_text(args, "owner"),
        " owner_provided=",
        gander::is_provided(args, "owner"),
        " template=",
        gander::get_text(args, "template"),
        " private=",
        gander::get_boolean(args, "private"),
        " positional_provided=",
        gander::is_provided(args, "name"),
    )
}

fn exec(_: ProjectCommands.show, args: ArgumentValues) {
    print("Show project: ", gander::get_text(args, "project"))
}
fn exec(_: ProjectCommands.archive, args: ArgumentValues) {
    print(
        "Preview archive: project=",
        gander::get_text(args, "project"),
        " confirmed=",
        gander::get_boolean(args, "force"),
    )
}
