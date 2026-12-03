import std;
import gander from "..";

struct Point {
    x: i64,
    y: i64,
}

// A custom type is converted by a global `parse` function when the handler
// calls the two-argument form of `gander::get`.
fn parse(text: const u8[:]) -> Point {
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
// the three-argument form of `gander::get`.
fn customParsers::parseLevel(text: const u8[:]) -> Level {
    let value, ok = parse_int(text);
    assert(ok);
    Level { value }
}

// Custom defaults are stored through their text form, so a format overload
// makes the default parseable again.
fn format(out: u8[>..]&, level: Level) {
    format(out, level.value);
}

enum CLI {
    point {
        const shortdesc: u8[:] = "Parse a point",
        const desc:      u8[:] = "Accepts an x:y pair",
        const arguments: ArgumentSchema = arguments([
            positional<Point>("point", "Point as x:y"),
            option<const u8[:]>("label", "", "Point label"),
            option<i64>("scale", 1, "Scale factor"),
            flag("verbose", "Print extra detail"),
        ]),
    },
    level {
        const shortdesc: u8[:] = "Read a level",
        const desc:      u8[:] = "Accepts an integer level",
        const arguments: ArgumentSchema = arguments([
            positional<Level>("level", Level { 2 }, "Level number"),
        ]),
    },
}

fn exec(args) { print("root") }
fn exec(_: CLI.point, args: ArgumentValues) {
    let point = gander::get<Point>(args, "point");
    print(
        "point: ",
        point.x,
        ",",
        point.y,
        " label=",
        gander::get<const u8[:]>(args, "label"),
        " scale=",
        gander::get<i64>(args, "scale"),
        " verbose=",
        gander::get<bool>(args, "verbose"),
    );
}
fn exec(_: CLI.level, args: ArgumentValues) {
    let level = gander::get<Level>(args, "level", customParsers::parseLevel);
    print("level: ", level.value, " provided=", gander::isProvided(args, "level"));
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
