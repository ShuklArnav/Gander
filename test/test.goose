import gander from "..";

enum CLI {
    command1 {
        const shortdesc: u8[:] = "",
        const desc:      u8[:] = "",
        const arguments: ArgumentSchema = arguments([
            option<i64>("some"),
            positional<const u8[:]>("scope", "default", ""),
        ]),
        const commands: Command1,
    },
    command2 {
        const shortdesc: u8[:]          = "",
        const desc:      u8[:]          = "",
        const arguments: ArgumentSchema = arguments([]),
        const commands:  Command2,
    },
}

enum Command1 {
    subcommand1 {
        const shortdesc: u8[:] = "",
        const desc:      u8[:] = "",
        const arguments: ArgumentSchema = arguments([
            positional<const u8[:]>("Some"),
        ]),
    },
    subcommand2 {
        const arguments: ArgumentSchema = arguments([]),
    },
}

enum Command2 {
    subcommand1 {
        const shortdesc: u8[:]          = "",
        const desc:      u8[:]          = "",
        const arguments: ArgumentSchema = arguments([]),
    },
    subcommand2 {
        const shortdesc: u8[:]          = "",
        const desc:      u8[:]          = "",
        const arguments: ArgumentSchema = arguments([]),
    },
}

fn exec(args) { print("Running `goose`") }
fn exec(_: CLI.command1, args: ArgumentValues) {
    print(
        "Running `goose command1` with --some=",
        gander::get<i64>(args, "some"),
        " scope=",
        gander::get<const u8[:]>(args, "scope"),
    )
}
fn exec(_: Command1.subcommand1, args: ArgumentValues) {
    print("Running `goose command1 subcommand1` with ", gander::get<const u8[:]>(args, "Some"))
}
fn exec(_: Command1.subcommand2, _args: ArgumentValues) {
    print("Running `goose command1 subcommand2`")
}
fn exec(_: Command2.subcommand1, _args: ArgumentValues) {}
fn exec(_: Command2.subcommand2, _args: ArgumentValues) {}
fn exec(_: CLI.command2, _args: ArgumentValues) {}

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
