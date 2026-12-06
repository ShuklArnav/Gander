/***********/
/* Imports */
/***********/

import dictionary;
import os;
import slice_pool;
import slot_pool;

import .model;
import .arguments;
import .defaults;
import .commands;
import .parser;
import .help;
import .run;

/*************/
/* Reexports */
/*************/

type Argument = gander::Argument;
type ArgumentValues = gander::ArgumentValues;

// Declare a required value option.
fn option<T>(
    name: const u8[:],
    desc: const u8[:] = "",
) -> gander::Argument {
    gander::option<T>(name, desc)
}

// Declare a value option with a default.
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

fn flag(
    name: const u8[:],
    desc: const u8[:] = "",
) -> gander::Argument {
    gander::flag(name, desc)
}

// Declare a required positional argument.
fn positional<T>(
    name: const u8[:],
    desc: const u8[:] = "",
) -> gander::Argument {
    gander::positional<T>(name, desc)
}

// Declare a positional argument whose value defaults when omitted.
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

// Build an argument list from declarations. Declaration order is preserved and
// also defines positional order. Names are checked for duplicates, and the text
// is copied into pooled storage so the list stays valid.
fn arguments(args: gander::Argument[:]) -> gander::Argument[:] {
    gander::arguments(args)
}

// Return a parsed argument by name. A `validation::parse` overload for `T`
// does the conversion.
fn getArg<T>(args: ArgumentValues&, name: const u8[:]) -> T {
    gander::getArg<T>(args, name)
}

// Return a parsed argument by name, converting a custom value with `parser`.
// The function value is passed after the named arguments:
// `getArg<CustomType>(args, "name", parseCustom)`.
fn getArg<T, F: fn(const u8[:], T) -> T>(
    args: ArgumentValues&,
    name: const u8[:],
) -> T {
    gander::getArg<T>(args, name, F)
}

// Whether the argument was explicitly present in the input.
fn isProvided(args: ArgumentValues&, name: const u8[:]) -> bool {
    gander::isProvided(args, name)
}
