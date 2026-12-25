//! Output conventions.
//!
//! * Human mode: plain lines on stdout.
//! * `--json`: exactly one JSON document on stdout — errors included — so
//!   stdout is always valid JSON in this mode. Diagnostics never go to
//!   stdout.
//! * `--verbose`: extra `[verbose]` lines on stderr only. Never stdout, so
//!   `--verbose --json` keeps stdout pure.
//! * No timestamps, no randomness: identical inputs produce identical bytes.

use serde_json::{json, Value};

use crate::error::PkgError;

#[derive(Debug, Clone, Copy)]
pub struct Output {
    pub json: bool,
    pub verbose: bool,
}

impl Output {
    pub fn new(json: bool, verbose: bool) -> Output {
        Output { json, verbose }
    }

    pub fn from(cli: &crate::cli::Cli) -> Output {
        Output::new(cli.json, cli.verbose)
    }

    /// Verbose diagnostic (stderr, only when `--verbose`).
    pub fn diag(&self, message: &str) {
        if self.verbose {
            eprintln!("[verbose] {message}");
        }
    }

    pub fn emit(&self, outcome: &Outcome) {
        if self.json {
            let text = serde_json::to_string(&outcome.json).unwrap_or_else(|_| "null".to_string());
            println!("{text}");
        } else {
            for line in &outcome.human {
                println!("{line}");
            }
        }
    }

    pub fn emit_error(&self, err: &PkgError) {
        if self.json {
            println!(
                "{}",
                json!({
                    "error": {
                        "kind": err.kind(),
                        "exit_code": err.exit_code(),
                        "message": err.message(),
                    }
                })
            );
        } else {
            eprintln!("error: {}", err.message());
        }
    }
}

/// What a command produced: a JSON value plus the equivalent human lines,
/// and the exit code (non-zero only for `doctor`, which reports and fails
/// in one go).
pub struct Outcome {
    pub json: Value,
    pub human: Vec<String>,
    pub exit_code: i32,
}

impl Outcome {
    pub fn new(json: Value, human: Vec<String>) -> Outcome {
        Outcome {
            json,
            human,
            exit_code: 0,
        }
    }

    pub fn with_exit_code(mut self, code: i32) -> Outcome {
        self.exit_code = code;
        self
    }
}
