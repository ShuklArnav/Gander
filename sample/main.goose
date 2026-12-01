import gander from "..";

import .src.init;

fn main() {
    let cli .= gander::CLI<CLI>(
        "work",
        "A small project and task manager CLI",
    );

    print("\x1b[91m", "Test 1", "\x1b[0m");
    cli.run<CLI>([
        "work",
        "project",
        "create",
        "Orion migration",
        "--owner",
        "alex",
        "--private",
    ]);

    print("\x1b[91m", "Test 2", "\x1b[0m");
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

    print("\x1b[91m", "Test 3", "\x1b[0m");
    cli.run<CLI>(["work", "project", "--help"]);
    print("\x1b[91m", "Test 4", "\x1b[0m");
    cli.run<CLI>(["work", "project", "create", "--private"]);
}
