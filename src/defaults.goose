// Default conversions and validation for the built-in argument types. Custom
// types provide their own `validation::parse`, `validation::validate`, and,
// when they have a default, `validation::repr` overloads.
fn validation::parse(text: const u8[:], _: const u8[:]) -> const u8[:], bool {
    return text, true;
}

fn validation::parse(text: const u8[:], _: bool) -> bool, bool {
    if text == "true" { return true, true; }
    if text == "false" { return false, true; }
    return false, false;
}

fn validation::parse(text: const u8[:], _: i64) -> i64, bool {
    return parse_int(text)
}

fn validation::repr(value: const u8[:]) -> u8[>..] {
    str(value)
}

fn validation::repr(value: bool) -> u8[>..] {
    str(value)
}

fn validation::repr(value: i64) -> u8[>..] {
    str(value)
}
