import gander from "..";

struct Command1Args {
    some:  gander::Argument<i64>         = gander::option<i64>("some"),
    scope: gander::Argument<const u8[:]> =
        gander::positional_default<const u8[:]>("scope", "default"),
}

struct Subcommand1Args {
    input: gander::Argument<const u8[:]> = gander::positional<const u8[:]>("Some"),
}

enum CLI {
    command1 {
        shortdesc: const u8[:] = "",
        desc:      const u8[:] = "",
        commands:  Command1,
        arguments: Command1Args = Command1Args { .. },
    },
    command2 {
        shortdesc: const u8[:] = "",
        desc:      const u8[:] = "",
        commands:  Command2,
        arguments: gander::EmptyArguments = gander::EmptyArguments {},
    },
}

enum Command1 {
    subcommand1 {
        shortdesc: const u8[:]     = "",
        desc:      const u8[:]     = "",
        arguments: Subcommand1Args = Subcommand1Args { .. },
    },
    subcommand2 {
        shortdesc: const u8[:]            = "",
        desc:      const u8[:]            = "",
        arguments: gander::EmptyArguments = gander::EmptyArguments {},
    },
}

enum Command2 {
    subcommand1 {
        shortdesc: const u8[:]            = "",
        desc:      const u8[:]            = "",
        arguments: gander::EmptyArguments = gander::EmptyArguments {},
    },
    subcommand2 {
        shortdesc: const u8[:]            = "",
        desc:      const u8[:]            = "",
        arguments: gander::EmptyArguments = gander::EmptyArguments {},
    },
}

fn exec(_: CLI) { print("Running `goose`") }
fn exec(_: CLI.command1, args: Command1Args) {
    print(
        "Running `goose command1` with --some=",
        args.some.value,
        " scope=",
        args.scope.value,
    )
}
fn exec(_: Command1.subcommand1, args: Subcommand1Args) {
    print("Running `goose command1 subcommand1` with ", args.input.value)
}
fn exec(_: Command1.subcommand2, _args: gander::EmptyArguments) {
    print("Running `goose command1 subcommand2`")
}
fn exec(_: Command2.subcommand1, _args: gander::EmptyArguments) {}
fn exec(_: Command2.subcommand2, _args: gander::EmptyArguments) {}
fn exec(_: CLI.command2, _args: gander::EmptyArguments) {}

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
