import std;
import gander from "..";

struct Point {
    x: i64,
    y: i64,
}

// A custom type is converted by a `validation::parse` overload when the handler
// calls the two-argument form of `gander::getArg`.
fn validation::parse(text: const u8[:], _: Point) -> Point {
    let parts = split(text, ':');
    assert(parts.len == 2);
    let x, xOk = parse_int(parts[0]);
    let y, yOk = parse_int(parts[1]);
    assert(xOk && yOk);
    Point { x, y }
}

struct Level {
    value: i64,
}

// An explicit conversion function can have any name and replaces `parse` in
// the three-argument form of `gander::getArg`.
fn customParsers::parseLevel(text: const u8[:], _: Level) -> Level {
    let value, ok = parse_int(text);
    assert(ok);
    Level { value }
}

// Custom defaults are stored through their text form, so a repr overload
// makes the default parseable again.
fn validation::repr(level: Level) -> u8[>..] {
    str(level.value)
}

enum CLI {
    point {
        const shortdesc: u8[:] = "Parse a point",
        const desc:      u8[:] = "Accepts an x:y pair",
        const arguments: Argument[:] = arguments([
            positional<Point>("point", "Point as x:y"),
            option<const u8[:]>("label", "", "Point label"),
            option<i64>("scale", 1, "Scale factor"),
            flag("verbose", "Print extra detail"),
        ]),
    },
    level {
        const shortdesc: u8[:] = "Read a level",
        const desc:      u8[:] = "Accepts an integer level",
        const arguments: Argument[:] = arguments([
            positional<Level>("level", Level { 2 }, "Level number"),
        ]),
    },
}

fn exec(args) { print("root") }
fn exec(_: CLI.point, args: ArgumentValues) {
    let point = args.getArg<Point>("point");
    print(
        "point: ",
        point.x,
        ",",
        point.y,
        " label=",
        args.getArg<const u8[:]>("label"),
        " scale=",
        args.getArg<i64>("scale"),
        " verbose=",
        args.getArg<bool>("verbose"),
    );
}

fn exec(_: CLI.level, args: ArgumentValues) {
    let level = args.getArg<Level>("level", customParsers::parseLevel);
    print("level: ", level.value, " provided=", args.isProvided("level"));
}

fn main() {
    let cli .= gander::CLI<CLI>("custom", "Custom argument types");
    cli.run<CLI>(["custom", "point", "3:4", "--label", "origin", "--scale", "2", "--verbose"]);
    cli.run<CLI>(["custom", "level"]);
    cli.run<CLI>(["custom", "level", "5"]);
    // Expected output:
    // root
    // point: 3,4 label=origin scale=2 verbose=true
    // root
    // level: 2 provided=false
    // root
    // level: 5 provided=true
}
