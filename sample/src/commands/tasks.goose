enum TaskCommands {
    list {
        const shortdesc: u8[:] = "List tasks",
        const desc:      u8[:] = "Filter tasks by project and status.",
        const arguments: Argument[:] = arguments([
            option<const u8[:]>("project", "", "Only show tasks for this project"),
            option<const u8[:]>("status", "", "Filter by open, blocked, or completed"),
            flag("include-completed", "Include completed tasks"),
        ]),
    },
    add {
        const shortdesc: u8[:]            = "Add a task",
        const desc:      u8[:]            = "Add a task to a project with an optional priority and due date.",
        const aliases:   const u8[:][..4] = ["a"],
        const arguments: Argument[:] = arguments([
            positional<const u8[:]>("title", "Task title"),
            option<const u8[:]>(["project", "proj"], "", "Project slug or identifier"),
            option<const u8[:]>("priority", "", "Task priority"),
            option<const u8[:]>("due", "", "Due date, for example 2026-12-15"),
            flag("blocked", "Mark the task as blocked"),
            sentinel("extra", "--@", "Extra task arguments after --@"),
        ]),
    },
    complete {
        const shortdesc: u8[:] = "Complete a task",
        const desc:      u8[:] = "Preview completion of a task with an optional completion note.",
        const arguments: Argument[:] = arguments([
            positional<const u8[:]>("task", "Task identifier"),
            option<const u8[:]>("note", "", "Short completion note"),
            flag("quiet", "Suppress notifications in a real implementation"),
        ]),
    },
}

fn exec(_: TaskCommands.list, ctx: ExecContext&) {
    print(
        "List tasks: project=",
        ctx.getArg<const u8[:]>("project"),
        " status=",
        ctx.getArg<const u8[:]>("status"),
        " includeCompleted=",
        ctx.getArg<bool>("include-completed"),
    )
}

fn exec(_: TaskCommands.add, ctx: ExecContext&) {
    print(
        "Add task: title=",
        ctx.getArg<const u8[:]>("title"),
        " project=",
        ctx.getArg<const u8[:]>("project"),
        " priority=",
        ctx.getArg<const u8[:]>("priority"),
        " due=",
        ctx.getArg<const u8[:]>("due"),
        " blocked=",
        ctx.getArg<bool>("blocked"),
    );
    let extra, valid = sentinelTokens(ctx.getArg<const u8[:]>("extra"));
    assert(valid);
    for token in extra {
        print(" extra=", token);
    }
}

fn exec(_: TaskCommands.complete, ctx: ExecContext&) {
    print(
        "Preview complete: task=",
        ctx.getArg<const u8[:]>("task"),
        " note=",
        ctx.getArg<const u8[:]>("note"),
        " quiet=",
        ctx.getArg<bool>("quiet"),
    )
}
