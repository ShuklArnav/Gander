/***********/
/* Imports */
/***********/

import dictionary;
import os;
import slice_pool;
import slot_pool;

import .model;
import .arguments;
import .context;
import .parser;
import .parsers.flag;
import .parsers.option;
import .parsers.positional;
import .parsers.sentinel;
import .defaults;
import .commands;
import .help;
import .run;

/*************/
/* Reexports */
/*************/

type Argument = gander::Argument;
type ArgumentRole = gander::ArgumentRole;
type ArgumentSet = gander::ArgumentSet;
type ExecContext = gander::ExecContext;
type ParserContext = gander::ParserContext;
type ParserResult = gander::ParserResult;

// Declare a boolean flag. Add `flag` to `parsing::parsers`.
fn flag(
    name: const u8[:],
    desc: const u8[:] = "",
) -> gander::Argument {
    gander::flag(name, desc)
}

// Declare a required value option. Add `option` to `parsing::parsers`.
fn option<T>(
    name: const u8[:],
    desc: const u8[:] = "",
) -> gander::Argument {
    gander::option<T>(name, desc)
}

// Declare a value option with a default. Add `option` to `parsing::parsers`.
//
// A `const u8[:]` default is passed with the three-argument form so it is not
// confused with a description: `option<const u8[:]>("name", value, desc)`.
fn option<T>(
    name:  const u8[:],
    value: T,
    desc:  const u8[:] = "",
) -> gander::Argument {
    gander::option<T>(name, value, desc)
}

// Declare a required positional argument. Add `positional` to
// `parsing::parsers`.
fn positional<T>(
    name: const u8[:],
    desc: const u8[:] = "",
) -> gander::Argument {
    gander::positional<T>(name, desc)
}

// Declare a positional argument whose value defaults when omitted. Add
// `positional` to `parsing::parsers`.
//
// A `const u8[:]` default is passed with the three-argument form so it is not
// confused with a description: `positional<const u8[:]>("name", value, desc)`.
fn positional<T>(
    name:  const u8[:],
    value: T,
    desc:  const u8[:] = "",
) -> gander::Argument {
    gander::positional<T>(name, value, desc)
}

// Declare a trailing argument. When `marker` appears, it and every remaining
// token are captured. Add `sentinel` to `parsing::parsers`. The capture is
// optional; check `isProvided(name)`.
fn sentinel(
    name:   const u8[:],
    marker: const u8[:],
    desc:   const u8[:] = "",
) -> gander::Argument {
    gander::sentinel(name, marker, desc)
}

// Decode the tokens captured by a `sentinel` argument.
fn sentinelTokens(text: const u8[:]) -> const u8[:][>..] {
    gander::sentinelTokens(text)
}

// Build an argument list from declarations. Declaration order is preserved and
// also defines positional order. Names are checked for duplicates, and the text
// is copied into pooled storage so the list stays valid.
fn arguments(args: gander::Argument[:]) -> gander::Argument[:] {
    gander::arguments(args)
}
