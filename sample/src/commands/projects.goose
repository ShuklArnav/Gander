enum ProjectCommands {
    list {
        const shortdesc: u8[:] = "List projects",
        const desc:      u8[:] = "Show active projects, with optional owner and archived filters.",
        const arguments: Argument[:] = arguments([
            option<const u8[:]>("owner", "", "Only show projects owned by this user"),
            flag(["all", "a"], "Include archived projects"),
        ]),
    },
    create {
        const shortdesc: u8[:]            = "Create a project",
        const desc:      u8[:]            = "Create a project record with an optional owner and visibility.",
        const aliases:   const u8[:][..4] = ["c"],
        const arguments: Argument[:] = arguments([
            positional<const u8[:]>("name", "Human-readable project name"),
            option<const u8[:]>(["owner", "o"], "", "Project owner"),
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

fn exec(_: ProjectCommands.list, ctx: ExecContext&) {
    print(
        "List projects: owner=",
        ctx.getArg<const u8[:]>("owner"),
        " includeArchived=",
        ctx.getArg<bool>("all"),
    )
}

fn exec(_: ProjectCommands.create, ctx: ExecContext&) {
    print(
        "Create project: name=",
        ctx.getArg<const u8[:]>("name"),
        " owner=",
        ctx.getArg<const u8[:]>("owner"),
        " ownerProvided=",
        ctx.getSource("owner") == gander::ArgumentSource.commandline,
        " template=",
        ctx.getArg<const u8[:]>("template"),
        " private=",
        ctx.getArg<bool>("private"),
        " positionalProvided=",
        ctx.getSource("name") == gander::ArgumentSource.commandline,
    )
}

fn exec(_: ProjectCommands.show, ctx: ExecContext&) {
    print("Show project: ", ctx.getArg<const u8[:]>("project"))
}
fn exec(_: ProjectCommands.archive, ctx: ExecContext&) {
    print(
        "Preview archive: project=",
        ctx.getArg<const u8[:]>("project"),
        " confirmed=",
        ctx.getArg<bool>("force"),
    )
}
