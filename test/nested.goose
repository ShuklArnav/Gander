import gander from "..";
import gander.defaults;

enum CLI {
    outer {
        const shortdesc: u8[:]       = "Outer command",
        const desc:      u8[:]       = "",
        const arguments: Argument[:] = arguments([]),
    },
    middle {
        const shortdesc: u8[:]       = "Middle command",
        const desc:      u8[:]       = "",
        const arguments: Argument[:] = arguments([]),
    },
    leaf {
        const shortdesc: u8[:] = "Leaf command",
        const desc:      u8[:] = "",
        const arguments: Argument[:] = arguments([
            option<const u8[:]>("tag", "", "Leaf tag"),
            option<i64>("depth", 0, "Leaf depth"),
        ]),
    },
    recurse {
        const shortdesc: u8[:] = "Recursive command",
        const desc:      u8[:] = "",
        const arguments: Argument[:] = arguments([
            option<const u8[:]>("marker", "", "Recursion marker"),
        ]),
    },
}

var rootRuns = 0;
var outerRuns = 0;
var middleRuns = 0;
var leafRuns = 0;
var leafOk = false;
var recurseRuns = 0;
var recurseOk = true;

fn exec(ctx: ExecContext&) {
    gander::defaultHandleErrors(ctx);
    gander::defaultHandleHelp(ctx);
    rootRuns += 1;
    if ctx.getArg<bool>("stop") { gander::stop(); }
}

recursive fn exec(_: CLI.outer, ctx: ExecContext&) {
    print("Running outer");
    outerRuns += 1;
    let root .= ctx.root;
    assert(root);
    root.run<CLI>(["nested", "middle"]);
    assert(!gander::shouldStop());
    assert(middleRuns == 1);
    assert(leafRuns == 2);
    // A nested stop does not stop the outer invocation.
    root.run<CLI>(["nested", "--stop", "leaf", "--tag", "blocked", "--depth", "9"]);
    assert(!gander::shouldStop());
    assert(leafRuns == 2);
    // An outer stop persists across a nested invocation, and the nested
    // invocation still starts with a fresh stop flag.
    gander::stop();
    assert(gander::shouldStop());
    root.run<CLI>(["nested", "leaf", "--tag", "after-outer-stop", "--depth", "3"]);
    assert(gander::shouldStop());
}

recursive fn exec(_: CLI.middle, ctx: ExecContext&) {
    print("Running middle");
    middleRuns += 1;
    let root .= ctx.root;
    assert(root);
    root.run<CLI>(["nested", "leaf", "--tag", "first", "--depth", "1"]);
    root.run<CLI>(["nested", "leaf", "--tag", "from-middle", "--depth", "2"]);
    assert(!gander::shouldStop());
}

fn exec(_: CLI.leaf, ctx: ExecContext&) {
    print("Running leaf");
    leafRuns += 1;
    let root .= ctx.root;
    let command .= ctx.command;
    assert(root);
    assert(command);
    assert(root.names[0] == "nested");
    assert(command.names[0] == "leaf");
    let tag = ctx.getArg<const u8[:]>("tag");
    let depth = ctx.getArg<i64>("depth");
    if leafRuns == 1 {
        assert(tag == "first");
        assert(depth == 1);
    } else if leafRuns == 2 {
        assert(tag == "from-middle");
        assert(depth == 2);
        leafOk = true;
    } else {
        assert(tag == "after-outer-stop");
        assert(depth == 3);
    }
}

recursive fn exec(_: CLI.recurse, ctx: ExecContext&) {
    print("Running recurse");
    recurseRuns += 1;
    let marker = ctx.getArg<const u8[:]>("marker");
    assert(marker == "deep");
    let root .= ctx.root;
    let command .= ctx.command;
    assert(root);
    assert(command);
    assert(root.names[0] == "nested");
    assert(command.names[0] == "recurse");
    if recurseRuns < 64 {
        root.run<CLI>(["nested", "recurse", "--marker", "deep"]);
    }
    // The caller's context, command links and arguments survive nested runs.
    let afterMarker = ctx.getArg<const u8[:]>("marker");
    let afterCommand .= ctx.command;
    assert(afterMarker == "deep");
    assert(afterCommand);
    assert(afterCommand.names[0] == "recurse");
    assert(root.names[0] == "nested");
    recurseOk = recurseOk && afterMarker == marker;
}

fn main() {
    let cli .= gander::CLI<CLI>(
        "nested",
        "Nested invocation test",
        arguments([flag("stop", "Stop the current invocation")]),
    );

    cli.run<CLI>(["nested", "outer"]);

    assert(rootRuns == 6);
    assert(outerRuns == 1);
    assert(middleRuns == 1);
    assert(leafRuns == 3);
    assert(leafOk);

    cli.run<CLI>(["nested", "recurse", "--marker", "deep"]);
    assert(recurseRuns == 64);
    assert(recurseOk);
    assert(rootRuns == 70);

    print("nested runs ok");
    // Expected output:
    // nested runs ok
}
