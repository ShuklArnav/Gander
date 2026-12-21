import gander from "..";

enum parsing::parsers {
    flag,
    option,
    positional,
}

enum CLI {
    serve {
        const shortdesc: u8[:] = "Serve a directory",
        const desc:      u8[:] = "",
        const arguments: Argument[:] = arguments([
            positional<const u8[:]>("input"),
        ]),
    },
}

fn exec(ctx: ExecContext&) {
    gander::defaultHandleErrors(ctx);
    gander::defaultHandleHelp(ctx);
    print(
        "root workspace=",
        ctx.getArg<const u8[:]>("workspace"),
        " workspaceProvided=",
        ctx.getSource("workspace") == gander::ArgumentSource.commandline,
        " verbose=",
        ctx.getArg<bool>("verbose"),
    )
}

fn exec(_: CLI.serve, ctx: ExecContext&) {
    let parent = ctx.parent;
    assert(parent);
    print(
        "serve input=",
        ctx.getArg<const u8[:]>("input"),
        " workspace=",
        parent.getArg<const u8[:]>("workspace"),
    )
}

fn main() {
    let cli .= gander::CLI<CLI>(
        "tool",
        "Global argument test",
        arguments([
            positional<const u8[:]>("workspace", "default", "Workspace name"),
            flag("verbose", "Show extra detail"),
        ]),
    );

    // A global positional is filled before `serve` is selected.
    cli.run<CLI>(["tool", "team-a", "--verbose", "serve", "input.txt"]);

    // A matching child name wins over an optional global positional.
    cli.run<CLI>(["tool", "serve", "input.txt"]);

    assert(gander::parse(cli, ["tool", "team-a", "serve", "input.txt"]));
    assert(gander::parse(cli, ["tool", "serve", "input.txt"]));
    assert(!gander::parse(cli, ["tool", "team-a", "team-b", "serve", "input.txt"]));
    assert(gander::parseError().len > 0);

    // Expected output:
    // root workspace=team-a workspaceProvided=true verbose=true
    // serve input=input.txt workspace=team-a
    // root workspace=default workspaceProvided=false verbose=false
    // serve input=input.txt workspace=default
}
