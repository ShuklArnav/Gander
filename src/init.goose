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

type Argument = gander::Argument;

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

fn arguments(args: gander::Argument[:]) -> gander::Argument[:] {
    gander::arguments(args)
}

fn get<T>(values: ArgumentValues&, name: const u8[:]) -> T {
    gander::get<T>(values, name)
}

fn get<T, F: fn(const u8[:]) -> T>(
    values: ArgumentValues&,
    name:   const u8[:],
) -> T {
    gander::get<T>(values, name, F)
}
