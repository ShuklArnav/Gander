import gander from "../../..";

struct TaskListArgs {
    project: gander::Argument<const u8[:]> =
        gander::option_default<const u8[:]>("project", "", "Only show tasks for this project"),
    status: gander::Argument<const u8[:]> =
        gander::option_default<const u8[:]>("status", "", "Filter by open, blocked, or completed"),
    include_completed: gander::Argument<bool> =
        gander::flag("include-completed", "Include completed tasks"),
}

struct TaskAddArgs {
    title: gander::Argument<const u8[:]> =
        gander::positional<const u8[:]>("title", "Task title"),
    project: gander::Argument<const u8[:]> =
        gander::option_default<const u8[:]>("project", "", "Project slug or identifier"),
    priority: gander::Argument<const u8[:]> =
        gander::option_default<const u8[:]>("priority", "", "Task priority"),
    due: gander::Argument<const u8[:]> =
        gander::option_default<const u8[:]>("due", "", "Due date, for example 2026-12-15"),
    blocked: gander::Argument<bool> =
        gander::flag("blocked", "Mark the task as blocked"),
}

struct TaskCompleteArgs {
    task: gander::Argument<const u8[:]> =
        gander::positional<const u8[:]>("task", "Task identifier"),
    note: gander::Argument<const u8[:]> =
        gander::option_default<const u8[:]>("note", "", "Short completion note"),
    quiet: gander::Argument<bool> =
        gander::flag("quiet", "Suppress notifications in a real implementation"),
}

enum TaskCommands {
    list {
        shortdesc: const u8[:]  = "List tasks",
        desc:      const u8[:]  = "Filter tasks by project and status.",
        arguments: TaskListArgs = TaskListArgs { .. },
    },
    add {
        shortdesc: const u8[:] = "Add a task",
        desc:      const u8[:] = "Add a task to a project with an optional priority and due date.",
        arguments: TaskAddArgs = TaskAddArgs { .. },
    },
    complete {
        shortdesc: const u8[:]      = "Complete a task",
        desc:      const u8[:]      = "Preview completion of a task with an optional completion note.",
        arguments: TaskCompleteArgs = TaskCompleteArgs { .. },
    },
}

fn exec(_: TaskCommands.list, args: TaskListArgs) {
    print(
        "List tasks: project=",
        args.project.value,
        " status=",
        args.status.value,
        " include_completed=",
        args.include_completed.value,
    )
}

fn exec(_: TaskCommands.add, args: TaskAddArgs) {
    print(
        "Add task: title=",
        args.title.value,
        " project=",
        args.project.value,
        " priority=",
        args.priority.value,
        " due=",
        args.due.value,
        " blocked=",
        args.blocked.value,
    )
}

fn exec(_: TaskCommands.complete, args: TaskCompleteArgs) {
    print(
        "Preview complete: task=",
        args.task.value,
        " note=",
        args.note.value,
        " quiet=",
        args.quiet.value,
    )
}
