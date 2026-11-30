import gander from "../../..";

enum TaskCommands {
    list {
        shortdesc: const u8[:]  = "List tasks",
        desc:      const u8[:]  = "Filter tasks by project and status.",
        arguments: gander::ArgumentSchema = gander::arguments([
            gander::option_default<const u8[:]>("project", "", "Only show tasks for this project"),
            gander::option_default<const u8[:]>("status", "", "Filter by open, blocked, or completed"),
            gander::flag("include-completed", "Include completed tasks"),
        ]),
    },
    add {
        shortdesc: const u8[:] = "Add a task",
        desc:      const u8[:] = "Add a task to a project with an optional priority and due date.",
        arguments: gander::ArgumentSchema = gander::arguments([
            gander::positional<const u8[:]>("title", "Task title"),
            gander::option_default<const u8[:]>("project", "", "Project slug or identifier"),
            gander::option_default<const u8[:]>("priority", "", "Task priority"),
            gander::option_default<const u8[:]>("due", "", "Due date, for example 2026-12-15"),
            gander::flag("blocked", "Mark the task as blocked"),
        ]),
    },
    complete {
        shortdesc: const u8[:]      = "Complete a task",
        desc:      const u8[:]      = "Preview completion of a task with an optional completion note.",
        arguments: gander::ArgumentSchema = gander::arguments([
            gander::positional<const u8[:]>("task", "Task identifier"),
            gander::option_default<const u8[:]>("note", "", "Short completion note"),
            gander::flag("quiet", "Suppress notifications in a real implementation"),
        ]),
    },
}

fn exec(_: TaskCommands.list, args: gander::ArgumentValues) {
    print(
        "List tasks: project=",
        gander::get_text(args, "project"),
        " status=",
        gander::get_text(args, "status"),
        " include_completed=",
        gander::get_boolean(args, "include-completed"),
    )
}

fn exec(_: TaskCommands.add, args: gander::ArgumentValues) {
    print(
        "Add task: title=",
        gander::get_text(args, "title"),
        " project=",
        gander::get_text(args, "project"),
        " priority=",
        gander::get_text(args, "priority"),
        " due=",
        gander::get_text(args, "due"),
        " blocked=",
        gander::get_boolean(args, "blocked"),
    )
}

fn exec(_: TaskCommands.complete, args: gander::ArgumentValues) {
    print(
        "Preview complete: task=",
        gander::get_text(args, "task"),
        " note=",
        gander::get_text(args, "note"),
        " quiet=",
        gander::get_boolean(args, "quiet"),
    )
}
