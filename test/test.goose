import gander from "..";

enum parsing::parsers {
    flag,
    option,
    positional,
    sentinel,
}

enum CLI {
    command1 {
        const shortdesc: u8[:] = "",
        const desc:      u8[:] = "",
        const arguments: Argument[:] = arguments([
            option<i64>("some"),
            positional<const u8[:]>("scope", "default", ""),
        ]),
        const commands: Command1,
    },
    command2 {
        const shortdesc: u8[:]       = "",
        const desc:      u8[:]       = "",
        const arguments: Argument[:] = arguments([]),
        const commands:  Command2,
    },
}

enum Command1 {
    subcommand1 {
        const shortdesc: u8[:] = "",
        const desc:      u8[:] = "",
        const arguments: Argument[:] = arguments([
            positional<const u8[:]>("Some"),
        ]),
    },
    subcommand2 {
        const arguments: Argument[:] = arguments([]),
    },
}

enum Command2 {
    subcommand1 {
        const shortdesc: u8[:]       = "",
        const desc:      u8[:]       = "",
        const arguments: Argument[:] = arguments([]),
    },
    subcommand2 {
        const shortdesc: u8[:]       = "",
        const desc:      u8[:]       = "",
        const arguments: Argument[:] = arguments([]),
    },
}

fn exec(ctx: ExecContext&) {
    gander::defaultHandleErrors(ctx);
    gander::defaultHandleHelp(ctx);
    print("Running `goose`")
}
fn exec(_: CLI.command1, ctx: ExecContext&) {
    print(
        "Running `goose command1` with --some=",
        ctx.getArg<i64>("some"),
        " scope=",
        ctx.getArg<const u8[:]>("scope"),
    )
}
fn exec(_: Command1.subcommand1, ctx: ExecContext&) {
    print("Running `goose command1 subcommand1` with ", ctx.getArg<const u8[:]>("Some"))
}
fn exec(_: Command1.subcommand2, _ctx: ExecContext&) {
    print("Running `goose command1 subcommand2`")
}
fn exec(_: Command2.subcommand1, _ctx: ExecContext&) {}
fn exec(_: Command2.subcommand2, _ctx: ExecContext&) {}
fn exec(_: CLI.command2, _ctx: ExecContext&) {}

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
