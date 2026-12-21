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
type ArgumentSource = gander::ArgumentSource;
type ExecContext = gander::ExecContext;
type ParserContext = gander::ParserContext;
type ParserResult = gander::ParserResult;

// Build an argument list from declarations. Declaration order is preserved and
// also defines positional order. Names are checked for duplicates, and the text
// is copied into pooled storage so the list stays valid.
fn arguments(args: gander::Argument[:]) -> gander::Argument[:] {
    gander::arguments(args)
}
