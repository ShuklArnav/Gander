import gander from "..";
import gander.defaults;

enum CLI {
    run {
        const shortdesc: u8[:] = "Run a program",
        const desc:      u8[:] = "",
        const arguments: Argument[:] = arguments([
            positional<const u8[:]>("program"),
            sentinel("args", "--@", "Trailing program arguments"),
        ]),
        const commands: RunCommands,
    },
    build {
        const shortdesc: u8[:] = "Build a target",
        const desc:      u8[:] = "",
        const arguments: Argument[:] = arguments([
            positional<const u8[:]>("target"),
        ]),
    },
    dash {
        const shortdesc: u8[:] = "Capture after --",
        const desc:      u8[:] = "",
        const arguments: Argument[:] = arguments([
            sentinel("rest", "--", "Tokens after --"),
        ]),
    },
}

enum RunCommands {
    child {
        const shortdesc: u8[:]       = "Run a child command",
        const desc:      u8[:]       = "",
        const arguments: Argument[:] = arguments([]),
    },
}

var childSelected = false;

fn exec(ctx: ExecContext&) {
    gander::defaultHandleErrors(ctx);
    gander::defaultHandleHelp(ctx);
    print("root")
}

fn exec(_: CLI.run, ctx: ExecContext&) {
    let tokens, valid = sentinelTokens(ctx.getArg<const u8[:]>("args"));
    assert(valid);
    print(
        "run: program=",
        ctx.getArg<const u8[:]>("program"),
        " provided=",
        ctx.getSource("args") == gander::ArgumentSource.commandline,
        " count=",
        tokens.len,
    );
    for token in tokens {
        print(" token=", token);
    }
}

fn exec(_: CLI.build, ctx: ExecContext&) {
    print("build: ", ctx.getArg<const u8[:]>("target"))
}

fn exec(_: CLI.dash, ctx: ExecContext&) {
    let tokens, valid = sentinelTokens(ctx.getArg<const u8[:]>("rest"));
    print("dash: count=", tokens.len, " valid=", valid);
}

fn exec(_: RunCommands.child, _ctx: ExecContext&) {
    childSelected = true;
}

fn main() {
    let cli .= gander::CLI<CLI>("tool", "A sentinel test");

    cli.run<CLI>(["tool", "run", "python", "--@", "-c", "print(1)"]);

    cli.run<CLI>(["tool", "run", "python"]);

    // The marker consumes every remaining token, so a command name after it is
    // captured instead of selecting a subcommand.
    childSelected = false;
    cli.run<CLI>(["tool", "run", "prog", "--@", "child"]);
    assert(!childSelected);

    // Without the marker, the same token selects the child command.
    childSelected = false;
    cli.run<CLI>(["tool", "run", "prog", "child"]);
    assert(childSelected);

    // `--` disables named parsing first, so a sentinel marker after it is not
    // recognized.
    assert(!gander::parse(cli, ["tool", "run", "--", "--@", "x"]));
    assert(gander::parseError().len > 0);

    // A repeated marker inside the capture is ordinary captured data.
    assert(gander::parse(cli, ["tool", "run", "prog", "--@", "--@", "x"]));

    // `--` is a valid sentinel marker; `-h` and `--help` remain reserved.
    assert(gander::parse(cli, ["tool", "dash"]));
    assert(gander::parse(cli, ["tool", "dash", "--", "x"]));

    // Expected output:
    // root
    // run: program=python provided=true count=2
    //  token=-c
    //  token=print(1)
    // root
    // run: program=python provided=false count=0
    // ... error and help for the `--` case and the selected child case.
}
