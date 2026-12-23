// Gander's default argument declarations, parser implementations, and value
// conversions. Import this module to opt into the default parser set.

import .validators;
import .parsers.flag;
import .parsers.option;
import .parsers.positional;
import .parsers.sentinel;

// The default parser registry. A program that needs additional parser variants
// defines its own `parsing::parsers` enum and imports the argument files it
// uses instead of importing this module.
enum parsing::parsers {
    flag,
    option,
    positional,
    sentinel { marker: const u8[:] },
}
