import std;
import gander from "..";
import gander.defaults;

enum CLI {
    install {
        const shortdesc: u8[:]            = "Install packages",
        const desc:      u8[:]            = "",
        const aliases:   const u8[:][..4] = ["i", "add"],
        const arguments: Argument[:] = arguments([
            flag(["all", "a"], "Install everything"),
            option<const u8[:]>(["target", "t"], "", "Target to install"),
            option<i64>(["jobs", "j"], 2, "Parallel jobs"),
            positional<const u8[:]>("package"),
        ]),
    },
    archive {
        const shortdesc: u8[:]            = "Archive packages",
        const desc:      u8[:]            = "",
        const aliases:   const u8[:][..4] = ["ar"],
        const arguments: Argument[:]      = arguments([]),
        const commands:  ArchiveCommands,
    },
}

enum ArchiveCommands {
    list {
        const shortdesc: u8[:]            = "List archives",
        const desc:      u8[:]            = "",
        const aliases:   const u8[:][..4] = ["ls"],
        const arguments: Argument[:] = arguments([
            flag(["all", "a"], "Include hidden entries"),
            option<i64>(["limit", "l"], 10, "Maximum entries"),
        ]),
    },
}

var selectedInstall = false;
var selectedArchive = false;
var selectedList = false;
var lastPackageOk = false;
var lastTargetOk = false;
var lastTargetEmpty = false;
var lastJobs: i64 = 0;
var lastAll = false;
var lastLimit: i64 = 0;

fn exec(ctx: ExecContext&) {
    gander::defaultHandleErrors(ctx);
    gander::defaultHandleHelp(ctx);
}

fn exec(_: CLI.install, ctx: ExecContext&) {
    selectedInstall = true;
    let package = ctx.getArg<const u8[:]>("package");
    let target = ctx.getArg<const u8[:]>("target");
    lastPackageOk = package == "app";
    lastTargetOk = target == "pkg";
    lastTargetEmpty = target == "";
    lastJobs = ctx.getArg<i64>("jobs");
    lastAll = ctx.getArg<bool>("all");
    assert(ctx.getSource("all") == gander::ArgumentSource.commandline || !lastAll);
    assert(ctx.getArg<bool>("a") == false);
    assert(ctx.getSource("a") == gander::ArgumentSource.unset);
}

fn exec(_: CLI.archive, _ctx: ExecContext&) {
    selectedArchive = true;
}

fn exec(_: ArchiveCommands.list, ctx: ExecContext&) {
    selectedList = true;
    lastAll = ctx.getArg<bool>("all");
    lastLimit = ctx.getArg<i64>("limit");
}

fn main() {
    let cli .= gander::CLI<CLI>("tool", "An alias test");

    // Canonical command and argument names.
    assert(gander::parse(cli, ["tool", "install", "--all", "--target", "pkg", "--jobs", "4", "app"]));
    cli.run<CLI>(["tool", "install", "--all", "--target", "pkg", "--jobs", "4", "app"]);
    assert(selectedInstall);
    assert(lastPackageOk);
    assert(lastTargetOk);
    assert(lastJobs == 4);
    assert(lastAll);

    // Aliased command with short flag and short option forms.
    selectedInstall = false;
    assert(gander::parse(cli, ["tool", "i", "-a", "-t", "pkg", "-j", "3", "app"]));
    cli.run<CLI>(["tool", "i", "-a", "-t", "pkg", "-j", "3", "app"]);
    assert(selectedInstall);
    assert(lastPackageOk);
    assert(lastTargetOk);
    assert(lastJobs == 3);
    assert(lastAll);

    // `=` forms work for short and long options and aliases.
    assert(gander::parse(cli, ["tool", "add", "-a", "-t=pkg", "-j=5", "app"]));
    cli.run<CLI>(["tool", "add", "-a", "-t=pkg", "-j=5", "app"]);
    assert(lastTargetOk);
    assert(lastJobs == 5);

    // Defaults still apply when only aliases are used for some arguments.
    cli.run<CLI>(["tool", "i", "app"]);
    assert(lastPackageOk);
    assert(lastTargetEmpty);
    assert(lastJobs == 2);
    assert(!lastAll);

    // Flags reject values through aliases.
    assert(!gander::parse(cli, ["tool", "i", "--all=true", "app"]));
    assert(gander::parseError().len > 0);
    assert(!gander::parse(cli, ["tool", "i", "-a=true", "app"]));
    assert(gander::parseError().len > 0);

    // Missing option values report an error.
    assert(!gander::parse(cli, ["tool", "i", "--target"]));
    assert(gander::parseError().len > 0);
    assert(!gander::parse(cli, ["tool", "i", "-t"]));
    assert(gander::parseError().len > 0);

    // Required positionals still apply through command aliases.
    assert(!gander::parse(cli, ["tool", "i"]));
    assert(gander::parseError().len > 0);
    assert(find(gander::parseError(), "package") >= 0);

    // Nested command aliases select the canonical child command.
    assert(gander::parse(cli, ["tool", "ar", "ls", "-a", "-l", "7"]));
    cli.run<CLI>(["tool", "ar", "ls", "-a", "-l", "7"]);
    assert(selectedArchive);
    assert(selectedList);
    assert(lastAll);
    assert(lastLimit == 7);

    // Canonical and alias command names keep working together.
    cli.run<CLI>(["tool", "archive", "list", "--all", "--limit=9"]);
    assert(lastAll);
    assert(lastLimit == 9);

    // Unknown aliases remain errors.
    assert(!gander::parse(cli, ["tool", "x"]));
    assert(gander::parseError().len > 0);
    assert(!gander::parse(cli, ["tool", "i", "-x", "app"]));
    assert(gander::parseError().len > 0);

    // The imperative command builder accepts aliases as its trailing parameter.
    let manual .= gander::CLI("manual", "Manual CLI");
    manual.command("install", "Install", "", ["i"]);
    assert(gander::parse(manual, ["manual", "i"]));
    assert(gander::parse(manual, ["manual", "install"]));
    assert(!gander::parse(manual, ["manual", "remove"]));

    // A required text option with a description resolves the name-list
    // overload rather than the default-value overload.
    let textCli .= gander::CLI("text", "Text option aliases", arguments([
        option<const u8[:]>(["value", "v"], "Text value"),
    ]));
    assert(gander::parse(textCli, ["text", "--value", "x"]));
    assert(gander::parse(textCli, ["text", "-v", "y"]));
    assert(!gander::parse(textCli, ["text", "-v"]));

    // Help requests through aliases still succeed.
    assert(gander::parse(cli, ["tool", "i", "--help"]));

    // Help lists canonical names first, followed by aliases.
    var help: u8[>..] = [];
    format(help, cli);
    assert(find(help, "install, i, add") >= 0);
    assert(find(help, "archive, ar") >= 0);
    assert(find(help, "list, ls") >= 0);
    assert(find(help, "(flag) all, a") >= 0);
    assert(find(help, "(option) target, t") >= 0);

    // Expected output: selected callbacks for the canonical and alias runs,
    // error and help output for failed parses and the help request.
}
