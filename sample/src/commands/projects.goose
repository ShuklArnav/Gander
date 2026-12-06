enum ProjectCommands {
    list {
        const shortdesc: u8[:] = "List projects",
        const desc:      u8[:] = "Show active projects, with optional owner and archived filters.",
        const arguments: Argument[:] = arguments([
            option<const u8[:]>("owner", "", "Only show projects owned by this user"),
            flag("all", "Include archived projects"),
        ]),
    },
    create {
        const shortdesc: u8[:] = "Create a project",
        const desc:      u8[:] = "Create a project record with an optional owner and visibility.",
        const arguments: Argument[:] = arguments([
            positional<const u8[:]>("name", "Human-readable project name"),
            option<const u8[:]>("owner", "", "Project owner"),
            option<const u8[:]>("template", "", "Name of a project template"),
            flag("private", "Mark the project as private"),
        ]),
    },
    show {
        const shortdesc: u8[:] = "Show a project",
        const desc:      u8[:] = "Display a project's summary and current status.",
        const arguments: Argument[:] = arguments([
            positional<const u8[:]>("project", "Project slug or identifier"),
        ]),
    },
    archive {
        const shortdesc: u8[:] = "Archive a project",
        const desc:      u8[:] = "Preview archiving a project; this sample does not change stored data.",
        const arguments: Argument[:] = arguments([
            positional<const u8[:]>("project", "Project slug or identifier"),
            flag("force", "Confirm the archive action"),
        ]),
    },
}

fn exec(_: ProjectCommands.list, args: ArgumentValues) {
    print(
        "List projects: owner=",
        args.getArg<const u8[:]>("owner"),
        " includeArchived=",
        args.getArg<bool>("all"),
    )
}

fn exec(_: ProjectCommands.create, args: ArgumentValues) {
    print(
        "Create project: name=",
        args.getArg<const u8[:]>("name"),
        " owner=",
        args.getArg<const u8[:]>("owner"),
        " ownerProvided=",
        args.isProvided("owner"),
        " template=",
        args.getArg<const u8[:]>("template"),
        " private=",
        args.getArg<bool>("private"),
        " positionalProvided=",
        args.isProvided("name"),
    )
}

fn exec(_: ProjectCommands.show, args: ArgumentValues) {
    print("Show project: ", args.getArg<const u8[:]>("project"))
}
fn exec(_: ProjectCommands.archive, args: ArgumentValues) {
    print(
        "Preview archive: project=",
        args.getArg<const u8[:]>("project"),
        " confirmed=",
        args.getArg<bool>("force"),
    )
}
