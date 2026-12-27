import gander from "..";
import gander.parsers.flag;
import gander.parsers.option;
import gander.parsers.positional;
import gander.validators;

// A user-defined parser set. The first three variants reuse Gander's built-in
// parser files; `hashOption` is a custom value option supplied by this file.
enum parsing::parsers {
    flag,
    option,
    positional,
    hashOption { marker: u8 = '#' },
}

fn hashOption(
    name: const u8[:],
    desc: const u8[:] = "",
) -> Argument {
    return gander::makeRequiredArgument<const u8[:]>(
        [name],
        parsing::parsers.hashOption { marker: '#' },
        desc,
    );
}

fn parsing::parser(
    kind:     parsing::parsers.hashOption,
    argument: gander::Argument,
    ctx:      gander::ParserContext&,
) -> gander::ParserResult {
    let current = ctx.token();
    if current.len < 2 || current[0] != kind.marker {
        return gander::ParserResult.noMatch;
    }
    if current[1..] != argument.names[0] {
        return gander::ParserResult.noMatch;
    }
    if !ctx.has(1) {
        ctx.fail("Missing value for #", argument.names[0]);
        return gander::ParserResult.failed;
    }

    ctx.record(argument.names[0], ctx.peek(1));
    ctx.advance(2);
    gander::ParserResult.matched
}

enum CLI {
    build {
        const shortdesc: u8[:] = "Build a target",
        const desc:      u8[:] = "",
        const arguments: Argument[:] = arguments([
            positional<const u8[:]>("target"),
            hashOption("define", "Compiler definition"),
            flag("release"),
        ]),
    },
}

fn exec(ctx: ExecContext&) {
    gander::defaultHandleErrors(ctx);
    gander::defaultHandleHelp(ctx);
    print("root")
}

fn exec(_: CLI.build, ctx: ExecContext&) {
    print(
        "build: ",
        ctx.getArg<const u8[:]>("target"),
        " define=",
        ctx.getArg<const u8[:]>("define"),
        " release=",
        ctx.getArg<bool>("release"),
    )
}

fn main() {
    let cli .= gander::CLI<CLI>("registry", "A custom parser test");
    cli.run<CLI>(["registry", "build", "app", "#define", "FAST=1", "--release"]);

    assert(gander::parse(cli, ["registry", "build", "app", "#define", "FAST=1"]));
    assert(!gander::parse(cli, ["registry", "build", "app", "#define"]));
    assert(gander::parseError().len > 0);

    // Expected output:
    // root
    // build: app define=FAST=1 release=true
}
