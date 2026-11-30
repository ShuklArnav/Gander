import gander from "../../..";

enum ProjectCommands {
    list {
        shortdesc: const u8[:]     = "List projects",
        desc:      const u8[:]     = "Show active projects, with optional owner and archived filters.",
        arguments: gander::ArgumentSchema = gander::arguments([
            gander::option_default<const u8[:]>("owner", "", "Only show projects owned by this user"),
            gander::flag("all", "Include archived projects"),
        ]),
    },
    create {
        shortdesc: const u8[:]       = "Create a project",
        desc:      const u8[:]       = "Create a project record with an optional owner and visibility.",
        arguments: gander::ArgumentSchema = gander::arguments([
            gander::positional<const u8[:]>("name", "Human-readable project name"),
            gander::option_default<const u8[:]>("owner", "", "Project owner"),
            gander::option_default<const u8[:]>("template", "", "Name of a project template"),
            gander::flag("private", "Mark the project as private"),
        ]),
    },
    show {
        shortdesc: const u8[:]     = "Show a project",
        desc:      const u8[:]     = "Display a project's summary and current status.",
        arguments: gander::ArgumentSchema = gander::arguments([
            gander::positional<const u8[:]>("project", "Project slug or identifier"),
        ]),
    },
    archive {
        shortdesc: const u8[:]        = "Archive a project",
        desc:      const u8[:]        = "Preview archiving a project; this sample does not change stored data.",
        arguments: gander::ArgumentSchema = gander::arguments([
            gander::positional<const u8[:]>("project", "Project slug or identifier"),
            gander::flag("force", "Confirm the archive action"),
        ]),
    },
}

fn exec(_: ProjectCommands.list, args: gander::ArgumentValues) {
    print(
        "List projects: owner=",
        gander::get_text(args, "owner"),
        " include_archived=",
        gander::get_boolean(args, "all"),
    )
}

fn exec(_: ProjectCommands.create, args: gander::ArgumentValues) {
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

fn exec(_: ProjectCommands.show, args: gander::ArgumentValues) {
    print("Show project: ", gander::get_text(args, "project"))
}
fn exec(_: ProjectCommands.archive, args: gander::ArgumentValues) {
    print(
        "Preview archive: project=",
        gander::get_text(args, "project"),
        " confirmed=",
        gander::get_boolean(args, "force"),
    )
}
