//! `pkg` — a local package-manager simulator.
//!
//! Everything the tool persists lives under a single data directory; the tool
//! never touches the network and never writes outside that directory.

pub mod cli;
pub mod commands;
pub mod error;
pub mod model;
pub mod output;
pub mod resolve;
pub mod store;

/// Run one invocation and return the process exit code:
/// 0 success, 2 usage, 3 not found, 4 operation failure.
pub fn run(cli: cli::Cli) -> i32 {
    let out = output::Output::from(&cli);
    match commands::execute(&cli, &out) {
        Ok(outcome) => {
            out.emit(&outcome);
            outcome.exit_code
        }
        Err(err) => {
            out.emit_error(&err);
            err.exit_code()
        }
    }
}
