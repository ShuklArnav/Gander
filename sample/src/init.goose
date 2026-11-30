import gander from "../..";
import .commands.projects;
import .commands.tasks;

enum CLI {
    project {
        shortdesc: const u8[:] = "Manage projects",
        desc:      const u8[:] = "Create, inspect, list, and archive project records.",
        commands:  ProjectCommands,
        arguments: gander::EmptyArguments = gander::EmptyArguments {},
    },
    task {
        shortdesc: const u8[:] = "Manage project tasks",
        desc:      const u8[:] = "Create, filter, and complete project tasks.",
        commands:  TaskCommands,
        arguments: gander::EmptyArguments = gander::EmptyArguments {},
    },
}

fn exec(_: CLI) {
    print("Gander project and task manager (demo; no files or network are changed)")
}

fn exec(_: CLI.project, _args: gander::EmptyArguments) { print("Project workspace") }
fn exec(_: CLI.task, _args: gander::EmptyArguments) { print("Task workspace") }

fn main() {
    let cli .= gander::CLI<CLI>(
        "work",
        "A small project and task manager CLI",
    );

    cli.run<CLI>([
        "work",
        "project",
        "create",
        "Orion migration",
        "--owner",
        "alex",
        "--private",
    ]);

    cli.run<CLI>([
        "work",
        "task",
        "add",
        "Prepare migration plan",
        "--project=orion",
        "--priority",
        "high",
        "--blocked",
    ]);

    cli.run<CLI>(["work", "project", "--help"]);
    cli.run<CLI>(["work", "project", "create", "--private"]);
}
