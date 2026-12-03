import gander from "..";

enum CLI {
    serve {
        const shortdesc: u8[:] = "Serve a directory",
        const desc:      u8[:] = "",
        const arguments: ArgumentSchema = arguments([
            positional<const u8[:]>("input"),
            positional<i64>("count", 1),
            flag("verbose", "Enable verbose output"),
            option<i64>("port", "Port number"),
            option<bool>("enabled", "Enable the service"),
            option<const u8[:]>("output", "result.txt", "Output path"),
        ]),
    },
}

fn exec(args) { print("root") }
fn exec(_: CLI.serve, args: ArgumentValues) {
    print(
        "serve: ",
        gander::isProvided(args, "verbose"),
        " ",
        gander::get<bool>(args, "verbose"),
        " ",
        gander::get<i64>(args, "port"),
        " ",
        gander::get<bool>(args, "enabled"),
        " ",
        gander::get<const u8[:]>(args, "output"),
        " ",
        gander::get<const u8[:]>(args, "input"),
        " ",
        gander::get<i64>(args, "count"),
        " ",
        gander::isProvided(args, "count"),
    )
}

fn customParser(command: gander::Command&, args: u8[:][:]) -> bool {
    gander::parse(command, args)
}

fn recordingParser(command: gander::Command&, _: u8[:][:]) -> bool {
    if command._commands.len != 1 { return false; }
    let serve = command._commands[0];
    assert(serve);
    gander::recordCommand(serve);
    gander::recordOption(serve, "port", "9091");
    gander::recordOption(serve, "enabled", "false");
    gander::recordPositional(serve, 0, "manual.txt");
    true
}

fn recordRequiredArguments(serve: gander::Command&) {
    gander::recordOption(serve, "port", "8080");
    gander::recordOption(serve, "enabled", "true");
    gander::recordPositional(serve, 0, "input.txt");
}

fn unknownOptionParser(command: gander::Command&, _: u8[:][:]) -> bool {
    let serve = command._commands[0];
    assert(serve);
    gander::recordCommand(serve);
    recordRequiredArguments(serve);
    gander::recordOption(serve, "unknown", "value");
    true
}

fn unknownFlagParser(command: gander::Command&, _: u8[:][:]) -> bool {
    let serve = command._commands[0];
    assert(serve);
    gander::recordCommand(serve);
    recordRequiredArguments(serve);
    gander::recordFlag(serve, "unknown");
    true
}

fn wrongKindParser(command: gander::Command&, _: u8[:][:]) -> bool {
    let serve = command._commands[0];
    assert(serve);
    gander::recordCommand(serve);
    recordRequiredArguments(serve);
    gander::recordFlag(serve, "port");
    true
}

fn outOfRangePositionalParser(command: gander::Command&, _: u8[:][:]) -> bool {
    let serve = command._commands[0];
    assert(serve);
    gander::recordCommand(serve);
    recordRequiredArguments(serve);
    gander::recordPositional(serve, 2, "extra.txt");
    true
}

fn unselectedCommandParser(command: gander::Command&, _: u8[:][:]) -> bool {
    let serve = command._commands[0];
    assert(serve);
    gander::recordCommand(serve);
    recordRequiredArguments(serve);
    gander::recordPositional(command, 0, "root.txt");
    true
}

fn main() {
    let cli .= gander::CLI<CLI>("tool", "A parser test");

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

    cli.run<CLI>(
        [
            "tool",
            "serve",
            "--port=9090",
            "--enabled=false",
            "--output=custom.txt",
            "custom-input.txt",
        ],
        customParser,
    );
    cli.run<CLI>(["tool", "serve", "--port=8081", "--enabled=true", "--", "-dash-input.txt"]);
    cli.run<CLI>(["tool", "serve", "--port=8082", "--enabled=true", "explicit.txt", "3"]);
    cli.run<CLI>(["tool", "serve"], recordingParser);
    gander::run<CLI>(cli, customParser);

    cli.run<CLI>(["tool"], unknownOptionParser);
    assert(gander::parseError().len > 0);

    cli.run<CLI>(["tool"], unknownFlagParser);
    assert(gander::parseError().len > 0);

    cli.run<CLI>(["tool"], wrongKindParser);
    assert(gander::parseError().len > 0);

    cli.run<CLI>(["tool"], outOfRangePositionalParser);
    assert(gander::parseError().len > 0);

    cli.run<CLI>(["tool"], unselectedCommandParser);
    assert(gander::parseError().len > 0);

    assert(!gander::parse(cli, ["tool", "serve", "--unknown", "input.txt"]));
    assert(gander::parseError().len > 0);

    assert(!gander::parse(cli, ["tool", "serve", "--output"]));
    assert(gander::parseError().len > 0);

    assert(!gander::parse(cli, ["tool", "serve"]));
    assert(gander::parseError().len > 0);

    assert(!gander::parse(cli, ["tool", "serve", "input.txt"]));
    assert(gander::parseError().len > 0);

    assert(!gander::parse(cli, ["tool", "serve", "--port=not-a-number", "input.txt"]));
    assert(gander::parseError().len > 0);

    assert(!gander::parse(cli, ["tool", "serve", "--port=9223372036854775808", "--enabled=true", "input.txt"]));
    assert(gander::parseError().len > 0);

    assert(gander::parse(cli, ["tool", "serve", "--port=-9223372036854775808", "--enabled=true", "input.txt"]));
    assert(!gander::parse(cli, ["tool", "serve", "--port=-9223372036854775809", "--enabled=true", "input.txt"]));
    assert(gander::parseError().len > 0);

    assert(!gander::parse(cli, ["tool", "serve", "--port=8080", "--enabled=maybe", "input.txt"]));
    assert(gander::parseError().len > 0);

    assert(!gander::parse(cli, ["tool", "serve", "one.txt", "two.txt"]));
    assert(gander::parseError().len > 0);

    cli.run<CLI>(["tool", "serve", "--unknown", "input.txt"]);
    cli.run<CLI>(["tool", "serve", "--help"]);
    // Expected output: the root callback prints once per run, including the
    // final help and error cases. Successful runs also print the serve
    // callback; invalid input shows an error and help and skips command
    // callbacks. Malformed custom records are rejected.
}
