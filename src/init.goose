/***********/
/* Imports */
/***********/

import dictionary;
import os;
import slice_pool;
import slot_pool;

import .cli;
import .parse;

/*************/
/* Reexports */
/*************/

fn option<T>(
    name: const u8[:],
    desc: const u8[:] = "",
) -> gander::Argument {
    gander::option<T>(name, desc)
}

fn option_default<T>(
    name:  const u8[:],
    value: T,
    desc:  const u8[:] = "",
) -> gander::Argument {
    gander::option_default<T>(name, value, desc)
}

fn flag(
    name: const u8[:],
    desc: const u8[:] = "",
) -> gander::Argument {
    gander::flag(name, desc)
}

fn positional<T>(
    name: const u8[:],
    desc: const u8[:] = "",
) -> gander::Argument {
    gander::positional<T>(name, desc)
}

fn positional_default<T>(
    name:  const u8[:],
    value: T,
    desc:  const u8[:] = "",
) -> gander::Argument {
    gander::positional_default<T>(name, value, desc)
}

fn arguments(specs: gander::Argument[:]) -> gander::ArgumentSchema {
    gander::arguments(specs)
}
