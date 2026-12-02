/***********/
/* Imports */
/***********/

import dictionary;
import os;
import slice_pool;
import slot_pool;

import .model;
import .arguments;
import .commands;
import .parser;
import .help;
import .run;

/*************/
/* Reexports */
/*************/

type ArgumentSchema = gander::ArgumentSchema;

fn option<T>(
    name: const u8[:],
    desc: const u8[:] = "",
) -> gander::Argument {
    gander::option<T>(name, desc)
}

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

fn positional<T>(
    name: const u8[:],
    desc: const u8[:] = "",
) -> gander::Argument {
    gander::positional<T>(name, desc)
}

fn positional<T>(
    name:  const u8[:],
    value: T,
    desc:  const u8[:] = "",
) -> gander::Argument {
    gander::positional<T>(name, value, desc)
}

fn arguments(specs: gander::Argument[:]) -> gander::ArgumentSchema {
    gander::arguments(specs)
}
