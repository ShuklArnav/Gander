import gander from "..";

enum CLI {
    serve {
        shortdesc: const u8[:] = "Serve a directory",
        desc:      const u8[:] = "",
        arguments: gander::ArgumentSchema = gander::arguments([
            gander::positional<const u8[:]>("input"),
            gander::positional<i64>("count", 1),
            gander::flag("verbose", "Enable verbose output"),
            gander::option<i64>("port", "Port number"),
            gander::option<bool>("enabled", "Enable the service"),
            gander::option<const u8[:]>("output", "result.txt", "Output path"),
        ]),
    },
}

fn exec(args) { print("root") }
fn exec(_: CLI.serve, args: gander::ArgumentValues) {
    print(
        "serve: ",
        gander::is_provided(args, "verbose"),
        " ",
        gander::get_boolean(args, "verbose"),
        " ",
        gander::get_integer(args, "port"),
        " ",
        gander::get_boolean(args, "enabled"),
        " ",
        gander::get_text(args, "output"),
        " ",
        gander::get_text(args, "input"),
        " ",
        gander::get_integer(args, "count"),
        " ",
        gander::is_provided(args, "count"),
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

fn record_required_arguments(serve: gander::Command&) {
    gander::record_option(serve, "port", "8080");
    gander::record_option(serve, "enabled", "true");
    gander::record_positional(serve, 0, "input.txt");
}

fn unknown_option_parser(command: gander::Command&, _: u8[:][:]) -> bool {
    let serve = command._commands[0];
    assert(serve);
    gander::record_command(serve);
    record_required_arguments(serve);
    gander::record_option(serve, "unknown", "value");
    true
}

fn unknown_flag_parser(command: gander::Command&, _: u8[:][:]) -> bool {
    let serve = command._commands[0];
    assert(serve);
    gander::record_command(serve);
    record_required_arguments(serve);
    gander::record_flag(serve, "unknown");
    true
}

fn wrong_kind_parser(command: gander::Command&, _: u8[:][:]) -> bool {
    let serve = command._commands[0];
    assert(serve);
    gander::record_command(serve);
    record_required_arguments(serve);
    gander::record_flag(serve, "port");
    true
}

fn out_of_range_positional_parser(command: gander::Command&, _: u8[:][:]) -> bool {
    let serve = command._commands[0];
    assert(serve);
    gander::record_command(serve);
    record_required_arguments(serve);
    gander::record_positional(serve, 2, "extra.txt");
    true
}

fn unselected_command_parser(command: gander::Command&, _: u8[:][:]) -> bool {
    let serve = command._commands[0];
    assert(serve);
    gander::record_command(serve);
    record_required_arguments(serve);
    gander::record_positional(command, 0, "root.txt");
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

    cli.run<CLI>(["tool"], unknown_option_parser);
    assert(gander::parse_error().len > 0);

    cli.run<CLI>(["tool"], unknown_flag_parser);
    assert(gander::parse_error().len > 0);

    cli.run<CLI>(["tool"], wrong_kind_parser);
    assert(gander::parse_error().len > 0);

    cli.run<CLI>(["tool"], out_of_range_positional_parser);
    assert(gander::parse_error().len > 0);

    cli.run<CLI>(["tool"], unselected_command_parser);
    assert(gander::parse_error().len > 0);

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
    // Expected output: the root callback prints once per run, including the
    // final help and error cases. Successful runs also print the serve
    // callback; invalid input shows an error and help and skips command
    // callbacks. Malformed custom records are rejected.
}
