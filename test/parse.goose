import gander from "..";

struct ServeArgs {
    input:   gander::Argument<const u8[:]> = gander::positional<const u8[:]>("input"),
    count:   gander::Argument<i64>         = gander::positional_default<i64>("count", 1),
    verbose: gander::Argument<bool>        = gander::flag("verbose", "Enable verbose output"),
    port:    gander::Argument<i64>         = gander::option<i64>("port", "Port number"),
    enabled: gander::Argument<bool>        = gander::option<bool>("enabled", "Enable the service"),
    output:  gander::Argument<const u8[:]> =
        gander::option_default<const u8[:]>("output", "result.txt", "Output path"),
}

enum CLI {
    serve {
        shortdesc: const u8[:] = "Serve a directory",
        desc:      const u8[:] = "",
        arguments: ServeArgs   = ServeArgs { .. },
    },
}

fn exec(_: CLI) { print("root") }
fn exec(_: CLI.serve, args: ServeArgs) {
    print(
        "serve: ",
        args.verbose.provided,
        " ",
        args.verbose.value,
        " ",
        args.port.value,
        " ",
        args.enabled.value,
        " ",
        args.output.value,
        " ",
        args.input.value,
        " ",
        args.count.value,
        " ",
        args.count.provided,
    )
}

fn custom_parser(command: gander::Command&, args: u8[:][:]) -> bool {
    gander::parse(command, args)
}

fn recording_parser(command: gander::Command&, _: u8[:][:]) -> bool {
    if command._commands.len != 1 { return false; }
    let serve = command._commands[0];
    assert(serve);
    gander::record_command(serve);
    gander::record_option(serve, "port", "9091");
    gander::record_option(serve, "enabled", "false");
    gander::record_positional(serve, 0, "manual.txt");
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
        custom_parser,
    );
    cli.run<CLI>(["tool", "serve", "--port=8081", "--enabled=true", "--", "-dash-input.txt"]);
    cli.run<CLI>(["tool", "serve", "--port=8082", "--enabled=true", "explicit.txt", "3"]);
    cli.run<CLI>(["tool", "serve"], recording_parser);
    gander::run<CLI>(cli, custom_parser);

    assert(!gander::parse(cli, ["tool", "serve", "--unknown", "input.txt"]));
    assert(gander::parse_error().len > 0);

    assert(!gander::parse(cli, ["tool", "serve", "--output"]));
    assert(gander::parse_error().len > 0);

    assert(!gander::parse(cli, ["tool", "serve"]));
    assert(gander::parse_error().len > 0);

    assert(!gander::parse(cli, ["tool", "serve", "input.txt"]));
    assert(gander::parse_error().len > 0);

    assert(!gander::parse(cli, ["tool", "serve", "--port=not-a-number", "input.txt"]));
    assert(gander::parse_error().len > 0);

    assert(!gander::parse(cli, ["tool", "serve", "--port=9223372036854775808", "--enabled=true", "input.txt"]));
    assert(gander::parse_error().len > 0);

    assert(gander::parse(cli, ["tool", "serve", "--port=-9223372036854775808", "--enabled=true", "input.txt"]));
    assert(!gander::parse(cli, ["tool", "serve", "--port=-9223372036854775809", "--enabled=true", "input.txt"]));
    assert(gander::parse_error().len > 0);

    assert(!gander::parse(cli, ["tool", "serve", "--port=8080", "--enabled=maybe", "input.txt"]));
    assert(gander::parse_error().len > 0);

    assert(!gander::parse(cli, ["tool", "serve", "one.txt", "two.txt"]));
    assert(gander::parse_error().len > 0);

    cli.run<CLI>(["tool", "serve", "--unknown", "input.txt"]);
    cli.run<CLI>(["tool", "serve", "--help"]);
    // Expected output: successful callbacks above; invalid input shows an
    // error and help without callbacks; --help also skips callbacks.
}
