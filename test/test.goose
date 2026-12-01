import gander from "..";

enum CLI {
    command1 {
        shortdesc: const u8[:] = "",
        desc:      const u8[:] = "",
        arguments: gander::ArgumentSchema = gander::arguments([
            gander::option<i64>("some"),
            gander::positional<const u8[:]>("scope", "default", ""),
        ]),
        commands: Command1,
    },
    command2 {
        shortdesc: const u8[:]            = "",
        desc:      const u8[:]            = "",
        arguments: gander::ArgumentSchema = gander::arguments([]),
        commands:  Command2,
    },
}

enum Command1 {
    subcommand1 {
        shortdesc: const u8[:] = "",
        desc:      const u8[:] = "",
        arguments: gander::ArgumentSchema = gander::arguments([
            gander::positional<const u8[:]>("Some"),
        ]),
    },
    subcommand2 {
        arguments: gander::ArgumentSchema = gander::arguments([]),
    },
}

enum Command2 {
    subcommand1 {
        shortdesc: const u8[:]            = "",
        desc:      const u8[:]            = "",
        arguments: gander::ArgumentSchema = gander::arguments([]),
    },
    subcommand2 {
        shortdesc: const u8[:]            = "",
        desc:      const u8[:]            = "",
        arguments: gander::ArgumentSchema = gander::arguments([]),
    },
}

fn exec(args) { print("Running `goose`") }
fn exec(_: CLI.command1, args: gander::ArgumentValues) {
    print(
        "Running `goose command1` with --some=",
        gander::get_integer(args, "some"),
        " scope=",
        gander::get_text(args, "scope"),
    )
}
fn exec(_: Command1.subcommand1, args: gander::ArgumentValues) {
    print("Running `goose command1 subcommand1` with ", gander::get_text(args, "Some"))
}
fn exec(_: Command1.subcommand2, _args: gander::ArgumentValues) {
    print("Running `goose command1 subcommand2`")
}
fn exec(_: Command2.subcommand1, _args: gander::ArgumentValues) {}
fn exec(_: Command2.subcommand2, _args: gander::ArgumentValues) {}
fn exec(_: CLI.command2, _args: gander::ArgumentValues) {}

fn main() {
    let cli .= gander::CLI<CLI>("goose", "The Goose runtime");
    cli.run<CLI>(["goose", "command1", "--some=42", "subcommand2"]);
    cli.run<CLI>(["goose", "command1", "--some=7", "team-a", "subcommand1", "input.txt"]);
    // Expected output:
    // Running `goose`
    // Running `goose command1` with --some=42 scope=default
    // Running `goose command1 subcommand2`
    // Running `goose`
    // Running `goose command1` with --some=7 scope=team-a
    // Running `goose command1 subcommand1` with input.txt
}
