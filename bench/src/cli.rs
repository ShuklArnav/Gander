//! Command-line surface (clap derive).
//!
//! Abbreviation inference (`inst` for `install`, `--verb` for `--verbose`) is
//! deliberately left disabled: clap's default. Ambiguous or mistyped input is
//! reported with a suggestion instead of being guessed.

use std::path::PathBuf;

use clap::{Parser, Subcommand};

#[derive(Parser, Debug)]
#[command(
    name = "pkg",
    version,
    about = "Local package-manager simulator (no network, one data directory)",
    long_about = None
)]
pub struct Cli {
    /// Data directory (overrides $PKG_DATA_DIR and the default ~/.pkg)
    #[arg(long, global = true, value_name = "DIR", env = "PKG_DATA_DIR")]
    pub data_dir: Option<PathBuf>,

    /// Emit a single machine-readable JSON document on stdout
    #[arg(long, global = true)]
    pub json: bool,

    /// Print verbose diagnostics to stderr
    #[arg(short = 'v', long, global = true)]
    pub verbose: bool,

    /// Do not change any state; print what would happen
    #[arg(long, global = true)]
    pub dry_run: bool,

    #[command(subcommand)]
    pub command: Command,
}

#[derive(Subcommand, Debug)]
pub enum Command {
    /// Manage local package repositories
    #[command(visible_alias = "repositories")]
    Repo {
        #[command(subcommand)]
        action: RepoAction,
    },

    /// Search repositories for packages (name or description, case-insensitive)
    #[command(visible_alias = "find")]
    Search {
        /// Substring to look for
        query: String,
    },

    /// Install one or more packages, resolving dependencies
    #[command(visible_alias = "add", visible_alias = "i")]
    Install {
        /// Package names (positional, repeatable)
        names: Vec<String>,
        /// Pin an exact version; requires exactly one name
        #[arg(long, value_name = "VERSION")]
        version: Option<String>,
    },

    /// Remove installed packages
    #[command(visible_alias = "rm", visible_alias = "uninstall")]
    Remove {
        /// Package names (positional, repeatable)
        names: Vec<String>,
        /// Also remove installed packages that depend on the targets
        #[arg(long)]
        cascade: bool,
    },

    /// Update installed packages (all of them when no name is given)
    #[command(visible_alias = "up")]
    Update {
        /// Package names (positional, repeatable, optional)
        #[arg(num_args = 0..)]
        names: Vec<String>,
    },

    /// Show details for a package (installed and/or available)
    #[command(visible_alias = "show")]
    Info {
        /// Package name
        name: String,
    },

    /// Read or write configuration values
    Config {
        #[command(subcommand)]
        action: ConfigAction,
    },

    /// Check the data directory for problems
    #[command(visible_alias = "health")]
    Doctor {
        /// Apply conservative fixes (never deletes or overwrites user data)
        #[arg(long)]
        fix: bool,
    },
}

#[derive(Subcommand, Debug)]
pub enum RepoAction {
    /// Register a local repository directory
    Add {
        /// Repository name
        name: String,
        /// Directory containing index.json (may contain spaces or Unicode)
        path: PathBuf,
    },
    /// Unregister repositories
    #[command(visible_alias = "rm")]
    Remove {
        /// Repository names (positional, repeatable)
        names: Vec<String>,
    },
    /// List configured repositories
    #[command(visible_alias = "ls")]
    List {},
}

#[derive(Subcommand, Debug)]
pub enum ConfigAction {
    /// Print the value of a configuration key
    Get {
        /// Configuration key
        key: String,
    },
    /// Set a configuration key
    Set {
        /// Configuration key
        key: String,
        /// Value
        value: String,
    },
    /// Remove a configuration key
    Unset {
        /// Configuration key
        key: String,
    },
}
