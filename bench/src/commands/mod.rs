//! Command dispatch and helpers shared by install/update.

mod config;
mod doctor;
mod install;
mod query;
mod remove;
mod repo;
mod update;

use std::collections::BTreeMap;

use serde_json::{json, Value};

use crate::cli::{Cli, Command};
use crate::error::Result;
use crate::model::InstalledEntry;
use crate::output::{Outcome, Output};
use crate::resolve::{Action, ActionKind, Plan};
use crate::store::Store;

pub fn execute(cli: &Cli, out: &Output) -> Result<Outcome> {
    let store = Store::open(cli.data_dir.as_deref())?;
    out.diag(&format!("data directory: {}", store.root().display()));
    match &cli.command {
        Command::Repo { action } => repo::run(&store, out, action, cli.dry_run),
        Command::Search { query } => query::search(&store, out, query),
        Command::Info { name } => query::info(&store, out, name),
        Command::Install { names, version } => {
            install::run(&store, out, names, version.as_deref(), cli.dry_run)
        }
        Command::Remove { names, cascade } => {
            remove::run(&store, out, names, *cascade, cli.dry_run)
        }
        Command::Update { names } => update::run(&store, out, names, cli.dry_run),
        Command::Config { action } => config::run(&store, out, action, cli.dry_run),
        Command::Doctor { fix } => doctor::run(&store, out, *fix, cli.dry_run),
    }
}

/// Apply every changing action of `plan` to the installed map.
pub fn apply_plan(installed: &mut BTreeMap<String, InstalledEntry>, plan: &Plan) {
    for action in &plan.actions {
        if action.kind == ActionKind::Keep {
            continue;
        }
        let package = action
            .package
            .as_ref()
            .expect("changing actions always carry their manifest");
        installed.insert(
            action.name.clone(),
            InstalledEntry {
                version: action.version.clone(),
                dependencies: package.dependencies.clone(),
                optional_dependencies: package.optional_dependencies.clone(),
            },
        );
    }
}

pub fn plan_changes_anything(plan: &Plan) -> bool {
    plan.actions.iter().any(|a| a.kind != ActionKind::Keep)
}

/// Shared rendering for install/update outcomes.
///
/// `keep_label` distinguishes the two commands in human output: keeps that are
/// command-line roots print as "already installed" / "up to date"; keeps for
/// transitive dependencies are verbose-only noise otherwise.
pub fn plan_outcome(out: &Output, plan: &Plan, dry_run: bool, keep_label: &str) -> Outcome {
    let mut human = Vec::new();
    let mut actions = Vec::new();
    for action in &plan.actions {
        actions.push(action_json(action));
        match action.kind {
            ActionKind::Keep => {
                let line = format!("{} {} {}", action.name, action.version, keep_label);
                if plan.roots.contains(&action.name) {
                    human.push(line);
                } else {
                    out.diag(&line);
                }
            }
            ActionKind::Install => {
                let line = format!(
                    "install {} {} (from {})",
                    action.name,
                    action.version,
                    action.repo.as_deref().unwrap_or("?")
                );
                human.push(dry_line(dry_run, line));
            }
            ActionKind::Upgrade | ActionKind::Downgrade => {
                let verb = if action.kind == ActionKind::Upgrade {
                    "upgrade"
                } else {
                    "downgrade"
                };
                let line = format!(
                    "{verb} {} {} -> {} (from {})",
                    action.name,
                    action
                        .from
                        .clone()
                        .map(|v| v.to_string())
                        .unwrap_or_default(),
                    action.version,
                    action.repo.as_deref().unwrap_or("?")
                );
                human.push(dry_line(dry_run, line));
            }
        }
    }
    Outcome::new(json!({ "dry_run": dry_run, "actions": actions }), human)
}

fn dry_line(dry_run: bool, line: String) -> String {
    if dry_run {
        format!("would {line}")
    } else {
        line
    }
}

fn action_json(action: &Action) -> Value {
    match action.kind {
        ActionKind::Keep => json!({
            "action": "keep",
            "name": action.name,
            "version": &action.version,
        }),
        ActionKind::Install => json!({
            "action": "install",
            "name": action.name,
            "version": &action.version,
            "repo": action.repo,
        }),
        ActionKind::Upgrade | ActionKind::Downgrade => {
            json!({
                "action": if action.kind == ActionKind::Upgrade { "upgrade" } else { "downgrade" },
                "name": action.name,
                "from": action.from,
                "to": &action.version,
                "repo": action.repo,
            })
        }
    }
}
