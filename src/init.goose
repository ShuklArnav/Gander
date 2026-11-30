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
) -> gander::Argument<T> {
    gander::option<T>(name, desc)
}

fn option_default<T>(
    name:  const u8[:],
    value: T,
    desc:  const u8[:] = "",
) -> gander::Argument<T> {
    gander::option_default<T>(name, value, desc)
}

fn flag(
    name: const u8[:],
    desc: const u8[:] = "",
) -> gander::Argument<bool> {
    gander::flag(name, desc)
}

fn positional<T>(
    name: const u8[:],
    desc: const u8[:] = "",
) -> gander::Argument<T> {
    gander::positional<T>(name, desc)
}

fn positional_default<T>(
    name:  const u8[:],
    value: T,
    desc:  const u8[:] = "",
) -> gander::Argument<T> {
    gander::positional_default<T>(name, value, desc)
}
