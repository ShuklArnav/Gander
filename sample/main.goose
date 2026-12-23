import gander from "..";
import gander.defaults;
// In your project, use this insead:
// import gander from "github.com/ShuklaArnav/Gander@latest";

import .src.init;

fn main() {
    let cli .= gander::CLI<CLI>(
        "work",
        "A small project and task manager CLI",
        arguments([flag("verbose", "Show extra detail")]),
    );

    print("\x1b[31m", "Test 1", "\x1b[0m");
    cli.run<CLI>([
        "work",
        "project",
        "create",
        "Orion migration",
        "--owner",
        "alex",
        "--private",
    ]);

    print("\x1b[31m", "Test 2", "\x1b[0m");
    cli.run<CLI>([
        "work",
        "task",
        "add",
        "Prepare migration plan",
        "--project=orion",
        "--priority",
        "high",
        "--blocked",
        "--@",
        "tag:urgent",
    ]);

    print("\x1b[31m", "Test 3", "\x1b[0m");
    cli.run<CLI>(["work", "project", "--help"]);
    print("\x1b[31m", "Test 4", "\x1b[0m");
    cli.run<CLI>(["work", "project", "create", "--private"]);
}
