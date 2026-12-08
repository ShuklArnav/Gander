namespace parsing;

// The default Gander parser set. A user can add extension variants here and
// provide matching `parsing::parser` overloads.
enum parsers {
    flag,
    option,
    positional,
    sentinel,
}
