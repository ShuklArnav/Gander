//! `pkg remove`

use std::collections::{BTreeMap, BTreeSet};

use serde_json::json;

use crate::error::{PkgError, Result};
use crate::model::{validate_name, InstalledEntry};
use crate::output::{Outcome, Output};
use crate::store::Store;

pub fn run(
    store: &Store,
    out: &Output,
    names: &[String],
    cascade: bool,
    dry_run: bool,
) -> Result<Outcome> {
    for name in names {
        validate_name("package", name)?;
    }
    let mut installed_file = store.load_installed()?;

    // All-or-nothing: every name must be installed before anything is touched.
    for name in names.iter().collect::<BTreeSet<_>>() {
        if !installed_file.packages.contains_key(name) {
            return Err(PkgError::not_found(format!(
                "package '{name}' is not installed"
            )));
        }
    }

    let roots: BTreeSet<String> = names.iter().cloned().collect();
    let removal = if cascade {
        cascade_closure(&roots, &installed_file.packages)
    } else {
        // Without --cascade, any installed package that depends on a target
        // (and is not itself being removed) blocks the operation.
        let mut blockers = Vec::new();
        for root in &roots {
            let dependents: Vec<String> = installed_file
                .packages
                .iter()
                .filter(|(name, _)| !roots.contains(*name))
                .filter(|(_, entry)| entry.dependencies.contains_key(root))
                .map(|(name, _)| name.clone())
                .collect();
            if !dependents.is_empty() {
                blockers.push(format!(
                    "cannot remove '{root}': installed package(s) depend on it: {} (use --cascade to remove them as well)",
                    dependents.join(", ")
                ));
            }
        }
        if !blockers.is_empty() {
            return Err(PkgError::failure(blockers.join("; ")));
        }
        roots.clone()
    };

    let mut human = Vec::new();
    let mut removed = Vec::new();
    for name in &removal {
        let version = installed_file.packages[name].version.clone();
        if !roots.contains(name) {
            out.diag(&format!("cascade: '{name}' is being removed because an installed package being removed depends on it"));
        }
        let verb = if dry_run { "would remove" } else { "remove" };
        human.push(format!("{verb} {name} {version}"));
        removed.push(json!({ "name": name, "version": version }));
    }

    if !dry_run {
        for name in &removal {
            installed_file.packages.remove(name);
        }
        store.ensure_root()?;
        store.save_installed(&installed_file)?;
        out.diag("wrote installed.json");
    }

    Ok(Outcome::new(
        json!({ "dry_run": dry_run, "cascade": cascade, "removed": removed }),
        human,
    ))
}

/// Roots plus every installed package that (transitively) requires them.
fn cascade_closure(
    roots: &BTreeSet<String>,
    installed: &BTreeMap<String, InstalledEntry>,
) -> BTreeSet<String> {
    let mut removal = roots.clone();
    loop {
        let mut grew = false;
        for (name, entry) in installed {
            if removal.contains(name) {
                continue;
            }
            if entry.dependencies.keys().any(|dep| removal.contains(dep)) {
                grew |= removal.insert(name.clone());
            }
        }
        if !grew {
            break;
        }
    }
    removal
}
