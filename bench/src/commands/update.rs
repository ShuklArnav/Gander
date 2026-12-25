//! `pkg update`

use std::collections::BTreeSet;

use crate::commands::{apply_plan, plan_changes_anything, plan_outcome};
use crate::error::{PkgError, Result};
use crate::model::validate_name;
use crate::output::{Outcome, Output};
use crate::resolve::{exact_req, verify_against_installed, Action, ActionKind, Catalog, Resolver};
use crate::store::Store;

pub fn run(store: &Store, out: &Output, names: &[String], dry_run: bool) -> Result<Outcome> {
    for name in names {
        validate_name("package", name)?;
    }
    let repos = store.load_repos()?;
    let catalog = Catalog::load(&repos.repositories)?;
    let mut installed_file = store.load_installed()?;

    let targets: Vec<String> = if names.is_empty() {
        installed_file.packages.keys().cloned().collect()
    } else {
        for name in names {
            if !installed_file.packages.contains_key(name) {
                return Err(PkgError::not_found(format!(
                    "package '{name}' is not installed"
                )));
            }
        }
        let mut seen = BTreeSet::new();
        names
            .iter()
            .filter(|name| seen.insert((*name).clone()))
            .cloned()
            .collect()
    };

    if targets.is_empty() {
        return Ok(Outcome::new(
            serde_json::json!({ "dry_run": dry_run, "actions": [] }),
            vec!["no installed packages".to_string()],
        ));
    }

    let mut resolver = Resolver::new(&catalog, &installed_file.packages);
    let mut roots = BTreeSet::new();
    let mut up_to_date: Vec<Action> = Vec::new();
    for name in &targets {
        let current = &installed_file.packages[name].version;
        match catalog.newest_after(name, current) {
            Some(newer) => {
                out.diag(&format!("updating {name}: {current} -> {newer}"));
                resolver.require(name, &exact_req(&newer))?;
            }
            None => {
                out.diag(&format!("{name} {current} is up to date"));
                up_to_date.push(Action {
                    kind: ActionKind::Keep,
                    name: name.clone(),
                    version: current.clone(),
                    from: None,
                    repo: None,
                    package: None,
                });
            }
        }
        roots.insert(name.clone());
    }

    let mut plan = resolver.plan();
    plan.roots = roots;
    plan.actions.extend(up_to_date);
    plan.actions.sort_by(|a, b| a.name.cmp(&b.name));

    // An upgrade must not break installed packages that are not part of it.
    verify_against_installed(&plan, &installed_file.packages)?;

    if !dry_run && plan_changes_anything(&plan) {
        apply_plan(&mut installed_file.packages, &plan);
        store.ensure_root()?;
        store.save_installed(&installed_file)?;
        out.diag("wrote installed.json");
    } else if dry_run {
        out.diag("dry run: no state was changed");
    }

    Ok(plan_outcome(out, &plan, dry_run, "up to date"))
}
