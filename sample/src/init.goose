import .commands.projects;
import .commands.tasks;

enum CLI {
    project {
        const shortdesc: u8[:]          = "Manage projects",
        const desc:      u8[:]          = "Create, inspect, list, and archive project records.",
        const arguments: ArgumentSchema = arguments([]),
        const commands:  ProjectCommands,
    },
    task {
        const shortdesc: u8[:]          = "Manage project tasks",
        const desc:      u8[:]          = "Create, filter, and complete project tasks.",
        const arguments: ArgumentSchema = arguments([]),
        const commands:  TaskCommands,
    },
    test {
        const shortdesc: u8[:]          = "Run integrated tests",
        const desc:      u8[:]          = "Run three tests to display this tool's functioning.",
        const arguments: ArgumentSchema = arguments([]),
    },
}

fn exec(args) {
    print("Gander project and task manager (demo; no files or network are changed)")
}

fn exec(_: CLI.project, _args: ArgumentValues) { print("Project workspace") }
fn exec(_: CLI.task, _args: ArgumentValues) { print("Task workspace") }
