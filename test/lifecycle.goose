import gander from "..";

enum parsing::parsers {
    flag,
    option,
    positional,
    sentinel,
}

var ran = 0;

enum CLI {
    work {
        const shortdesc: u8[:]       = "Do some work",
        const desc:      u8[:]       = "",
        const arguments: Argument[:] = arguments([]),
    },
}

fn exec(ctx: ExecContext&) {
    gander::defaultHandleErrors(ctx);
    gander::defaultHandleHelp(ctx);
    print("root");
    if ctx.getGlobal<bool>("stop") {
        gander::stop();
    }
}

fn exec(_: CLI.work, _ctx: ExecContext&) {
    ran += 1;
}

fn main() {
    let cli .= gander::CLI<CLI>(
        "lifecycle",
        "Lifecycle test",
        arguments([flag("stop", "Skip command callbacks")]),
    );

    cli.run<CLI>(["lifecycle", "--stop", "work"]);
    assert(ran == 0);

    cli.run<CLI>(["lifecycle", "work"]);
    assert(ran == 1);

    // A command callback can call `gander::exit` when it wants process exit;
    // returning from a callback never does so on its own.
}
