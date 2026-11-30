import gander from "../../..";

struct ProjectListArgs {
    owner: gander::Argument<const u8[:]> =
        gander::option_default<const u8[:]>("owner", "", "Only show projects owned by this user"),
    all: gander::Argument<bool> =
        gander::flag("all", "Include archived projects"),
}

struct ProjectCreateArgs {
    name: gander::Argument<const u8[:]> =
        gander::positional<const u8[:]>("name", "Human-readable project name"),
    owner: gander::Argument<const u8[:]> =
        gander::option_default<const u8[:]>("owner", "", "Project owner"),
    template: gander::Argument<const u8[:]> =
        gander::option_default<const u8[:]>("template", "", "Name of a project template"),
    private: gander::Argument<bool> =
        gander::flag("private", "Mark the project as private"),
}

struct ProjectShowArgs {
    project: gander::Argument<const u8[:]> =
        gander::positional<const u8[:]>("project", "Project slug or identifier"),
}

struct ProjectArchiveArgs {
    project: gander::Argument<const u8[:]> =
        gander::positional<const u8[:]>("project", "Project slug or identifier"),
    force: gander::Argument<bool> =
        gander::flag("force", "Confirm the archive action"),
}

enum ProjectCommands {
    list {
        shortdesc: const u8[:]     = "List projects",
        desc:      const u8[:]     = "Show active projects, with optional owner and archived filters.",
        arguments: ProjectListArgs = ProjectListArgs { .. },
    },
    create {
        shortdesc: const u8[:]       = "Create a project",
        desc:      const u8[:]       = "Create a project record with an optional owner and visibility.",
        arguments: ProjectCreateArgs = ProjectCreateArgs { .. },
    },
    show {
        shortdesc: const u8[:]     = "Show a project",
        desc:      const u8[:]     = "Display a project's summary and current status.",
        arguments: ProjectShowArgs = ProjectShowArgs { .. },
    },
    archive {
        shortdesc: const u8[:]        = "Archive a project",
        desc:      const u8[:]        = "Preview archiving a project; this sample does not change stored data.",
        arguments: ProjectArchiveArgs = ProjectArchiveArgs { .. },
    },
}

fn exec(_: ProjectCommands.list, args: ProjectListArgs) {
    print(
        "List projects: owner=",
        args.owner.value,
        " include_archived=",
        args.all.value,
    )
}

fn exec(_: ProjectCommands.create, args: ProjectCreateArgs) {
    print(
        "Create project: name=",
        args.name.value,
        " owner=",
        args.owner.value,
        " owner_provided=",
        args.owner.provided,
        " template=",
        args.template.value,
        " private=",
        args.private.value,
        " positional_provided=",
        args.name.provided,
    )
}

fn exec(_: ProjectCommands.show, args: ProjectShowArgs) {
    print("Show project: ", args.project.value)
}

fn exec(_: ProjectCommands.archive, args: ProjectArchiveArgs) {
    print(
        "Preview archive: project=",
        args.project.value,
        " confirmed=",
        args.force.value,
    )
}
