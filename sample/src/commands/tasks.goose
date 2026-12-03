enum TaskCommands {
    list {
        const shortdesc: u8[:] = "List tasks",
        const desc:      u8[:] = "Filter tasks by project and status.",
        const arguments: ArgumentSchema = arguments([
            option<const u8[:]>("project", "", "Only show tasks for this project"),
            option<const u8[:]>("status", "", "Filter by open, blocked, or completed"),
            flag("include-completed", "Include completed tasks"),
        ]),
    },
    add {
        const shortdesc: u8[:] = "Add a task",
        const desc:      u8[:] = "Add a task to a project with an optional priority and due date.",
        const arguments: ArgumentSchema = arguments([
            positional<const u8[:]>("title", "Task title"),
            option<const u8[:]>("project", "", "Project slug or identifier"),
            option<const u8[:]>("priority", "", "Task priority"),
            option<const u8[:]>("due", "", "Due date, for example 2026-12-15"),
            flag("blocked", "Mark the task as blocked"),
        ]),
    },
    complete {
        const shortdesc: u8[:] = "Complete a task",
        const desc:      u8[:] = "Preview completion of a task with an optional completion note.",
        const arguments: ArgumentSchema = arguments([
            positional<const u8[:]>("task", "Task identifier"),
            option<const u8[:]>("note", "", "Short completion note"),
            flag("quiet", "Suppress notifications in a real implementation"),
        ]),
    },
}

fn exec(_: TaskCommands.list, args: ArgumentValues) {
    print(
        "List tasks: project=",
        gander::get<const u8[:]>(args, "project"),
        " status=",
        gander::get<const u8[:]>(args, "status"),
        " includeCompleted=",
        gander::get<bool>(args, "include-completed"),
    )
}

fn exec(_: TaskCommands.add, args: ArgumentValues) {
    print(
        "Add task: title=",
        gander::get<const u8[:]>(args, "title"),
        " project=",
        gander::get<const u8[:]>(args, "project"),
        " priority=",
        gander::get<const u8[:]>(args, "priority"),
        " due=",
        gander::get<const u8[:]>(args, "due"),
        " blocked=",
        gander::get<bool>(args, "blocked"),
    )
}

fn exec(_: TaskCommands.complete, args: ArgumentValues) {
    print(
        "Preview complete: task=",
        gander::get<const u8[:]>(args, "task"),
        " note=",
        gander::get<const u8[:]>(args, "note"),
        " quiet=",
        gander::get<bool>(args, "quiet"),
    )
}
