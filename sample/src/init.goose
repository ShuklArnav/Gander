import .parsing;
import .commands.projects;
import .commands.tasks;

enum CLI {
    project {
        const shortdesc: u8[:]       = "Manage projects",
        const desc:      u8[:]       = "Create, inspect, list, and archive project records.",
        const arguments: Argument[:] = arguments([]),
        const commands:  ProjectCommands,
    },
    task {
        const shortdesc: u8[:]       = "Manage project tasks",
        const desc:      u8[:]       = "Create, filter, and complete project tasks.",
        const arguments: Argument[:] = arguments([]),
        const commands:  TaskCommands,
    },
}

fn exec(ctx: ExecContext&) {
    gander::defaultHandleErrors(ctx);
    gander::defaultHandleHelp(ctx);
    print("Gander project and task manager (demo; no files or network are changed)")
}

fn exec(_: CLI.project, ctx: ExecContext&) {
    let root = ctx.findRoot();
    print("Project workspace (verbose=", root.getArg<bool>("verbose"), ")")
}
fn exec(_: CLI.task, _ctx: ExecContext&) { print("Task workspace") }
