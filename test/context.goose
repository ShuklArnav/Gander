import gander from "..";
import gander.defaults;

enum CLI {
    outer {
        const shortdesc: u8[:]       = "Outer command",
        const desc:      u8[:]       = "",
        const arguments: Argument[:] = arguments([]),
    },
    inner {
        const shortdesc: u8[:] = "Inner command",
        const desc:      u8[:] = "",
        const arguments: Argument[:] = arguments([
            option<const u8[:]>("label", "", "Nested label"),
        ]),
    },
}

var rootRuns = 0;
var outerRuns = 0;
var innerRuns = 0;
var innerLabelOk = false;

fn exec(ctx: ExecContext&) {
    gander::defaultHandleErrors(ctx);
    gander::defaultHandleHelp(ctx);
    rootRuns += 1;

    let command = ctx.command;
    let root = ctx.root;
    assert(command);
    assert(root);
    assert(command.name == "context");
    assert(root.name == "context");
    assert(gander::sameCommand(command, root));
}

fn exec(_: CLI.outer, ctx: ExecContext&) {
    outerRuns += 1;

    let command .= ctx.command;
    let root .= ctx.root;
    assert(command);
    assert(root);
    assert(command.name == "outer");
    assert(root.name == "context");
    assert(!gander::sameCommand(command, root));

    let rootContext .= ctx.findRoot();
    let rootCommand .= rootContext.command;
    let rootRoot .= rootContext.root;
    assert(rootCommand);
    assert(rootRoot);
    assert(rootCommand.name == "context");
    assert(rootRoot.name == "context");
    if rootContext.parent { assert(false); }
}

fn exec(_: CLI.inner, ctx: ExecContext&) {
    innerRuns += 1;

    let command .= ctx.command;
    let root .= ctx.root;
    assert(command);
    assert(root);
    assert(command.name == "inner");
    assert(root.name == "context");
    innerLabelOk = ctx.getArg<const u8[:]>("label") == "from-outer";
}

fn main() {
    let cli .= gander::CLI<CLI>("context", "Context attribute test");
    cli.run<CLI>(["context", "outer"]);

    assert(rootRuns == 1);
    assert(outerRuns == 1);
    assert(innerRuns == 0);
    assert(!innerLabelOk);

    print("context attributes ok");
    // Expected output:
    // context attributes ok
}
