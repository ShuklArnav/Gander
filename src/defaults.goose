// Default conversions for the built-in argument types. Custom types provide
// their own `parse` and, when they have a default, `repr` overloads.
fn parse(text: const u8[:], _: const u8[:]) -> const u8[:] {
    return text;
}

fn parse(text: const u8[:], _: bool) -> bool {
    if text == "true" { return true; }
    if text == "false" { return false; }
    abort("invalid boolean argument");
}

fn parse(text: const u8[:], _: i64) -> i64 {
    let parsed = gander::parseInteger(text);
    if !parsed.valid { abort("invalid integer argument"); }
    parsed.value
}

fn repr(value: const u8[:]) -> u8[>..] {
    str(value)
}

fn repr(value: bool) -> u8[>..] {
    str(value)
}

fn repr(value: i64) -> u8[>..] {
    str(value)
}
