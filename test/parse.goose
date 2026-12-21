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
            positional<i64>("count", 1),
            flag("verbose", "Enable verbose output"),
            option<i64>("port", "Port number"),
            option<bool>("enabled", "Enable the service"),
            option<const u8[:]>("output", "result.txt", "Output path"),
        ]),
    },
}

fn exec(ctx: ExecContext&) {
    gander::defaultHandleErrors(ctx);
    gander::defaultHandleHelp(ctx);
    print("root", " profile=", ctx.getArg<const u8[:]>("profile"));
}

var lastPortValid = false;
var lastEnabledValid = false;
var lastCountValid = false;

fn exec(_: CLI.serve, ctx: ExecContext&) {
    const parent .= ctx.parent;
    const profile = if parent {
        parent.getArg<const u8[:]>("profile")
    } else {
        "null"
    };
    let port, portOk = ctx.getArg<i64>("port");
    let enabled, enabledOk = ctx.getArg<bool>("enabled");
    let count, countOk = ctx.getArg<i64>("count");
    lastPortValid = portOk;
    lastEnabledValid = enabledOk;
    lastCountValid = countOk;
    print(
        "serve: ",
        ctx.getSource("verbose") == gander::ArgumentSource.commandline,
        " ",
        ctx.getArg<bool>("verbose"),
        " ",
        port,
        " ",
        enabled,
        " ",
        ctx.getArg<const u8[:]>("output"),
        " ",
        ctx.getArg<const u8[:]>("input"),
        " ",
        count,
        " ",
        ctx.getSource("count") == gander::ArgumentSource.commandline,
        " profile=",
        profile,
        " valid=",
        portOk,
        ",",
        enabledOk,
        ",",
        countOk,
    )
}

fn main() {
    let cli .= gander::CLI<CLI>(
        "tool",
        "A parser test",
        arguments([option<const u8[:]>("profile", "dev", "Global profile")]),
    );

    cli.run<CLI>([
        "tool",
        "serve",
        "--verbose",
        "--port",
        "8080",
        "--enabled",
        "true",
        "--output",
        "result.txt",
        "input.txt",
    ]);

    cli.run<CLI>([
        "tool",
        "serve",
        "--port=9090",
        "--enabled=false",
        "--output=custom.txt",
        "custom-input.txt",
    ]);

    cli.run<CLI>(["tool", "serve", "--port=8081", "--enabled=true", "--", "-dash-input.txt"]);
    cli.run<CLI>(["tool", "serve", "--port=8082", "--enabled=true", "explicit.txt", "3"]);
    cli.run<CLI>(["tool", "--profile", "prod", "serve", "--port=8084", "--enabled=true", "global.txt"]);

    assert(gander::parse(cli, ["tool", "serve", "--port=8083", "--enabled=true", "input.txt"]));
    assert(gander::parse(cli, ["tool", "--profile=prod", "serve", "--port=8083", "--enabled=true", "input.txt"]));
    assert(gander::parse(cli, ["tool", "--profile", "serve", "serve", "--port=8083", "--enabled=true", "input.txt"]));
    assert(!gander::parse(cli, ["tool", "serve", "--profile", "prod", "input.txt"]));
    assert(gander::parseError().len > 0);
    assert(!gander::parse(cli, ["tool", "--profile", "serve", "input.txt"]));
    assert(gander::parseError().len > 0);

    assert(!gander::parse(cli, ["tool", "serve", "--unknown", "input.txt"]));
    assert(gander::parseError().len > 0);

    assert(!gander::parse(cli, ["tool", "serve", "--output"]));
    assert(gander::parseError().len > 0);

    assert(!gander::parse(cli, ["tool", "serve"]));
    assert(gander::parseError().len > 0);

    assert(!gander::parse(cli, ["tool", "serve", "input.txt"]));
    assert(gander::parseError().len > 0);

    // Built-in conversion validity is reported by getArg, not parse.
    cli.run<CLI>(["tool", "serve", "--port=not-a-number", "--enabled=true", "input.txt"]);
    assert(!lastPortValid && lastEnabledValid && lastCountValid);
    cli.run<CLI>(["tool", "serve", "--port=9223372036854775808", "--enabled=true", "input.txt"]);
    assert(!lastPortValid && lastEnabledValid && lastCountValid);
    cli.run<CLI>(["tool", "serve", "--port=-9223372036854775808", "--enabled=true", "input.txt"]);
    assert(lastPortValid && lastEnabledValid && lastCountValid);
    cli.run<CLI>(["tool", "serve", "--port=-9223372036854775809", "--enabled=true", "input.txt"]);
    assert(!lastPortValid && lastEnabledValid && lastCountValid);
    cli.run<CLI>(["tool", "serve", "--port=8080", "--enabled=maybe", "input.txt"]);
    assert(lastPortValid && !lastEnabledValid && lastCountValid);
    cli.run<CLI>(["tool", "serve", "--port=8080", "--enabled=true", "one.txt", "two.txt"]);
    assert(lastPortValid && lastEnabledValid && !lastCountValid);

    assert(!gander::parse(cli, ["tool", "serve", "--port=8080", "--enabled=true", "one.txt", "two.txt", "three.txt"]));
    assert(gander::parseError().len > 0);

    assert(gander::parse(cli, ["tool", "serve", "--help"]));
    assert(gander::parseError().len == 0);

    cli.run<CLI>(["tool", "serve", "--unknown", "input.txt"]);
    cli.run<CLI>(["tool", "serve", "--help"]);
    // Expected output: successful runs print root and serve callbacks. Invalid
    // input prints an error and help and skips the serve callback. Built-in
    // conversion failures still run the callback and report valid=false. Help
    // prints the command tree and skips the serve callback.
}
