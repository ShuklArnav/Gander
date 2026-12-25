//! `pkg doctor`
//!
//! Checks the data directory end to end. `--fix` is deliberately
//! conservative: it only *creates* things that are missing (the data
//! directory, empty default state files). It never deletes or overwrites
//! existing files — a malformed state file is reported, not rewritten.

use std::path::Path;

use serde::de::DeserializeOwned;
use serde::Serialize;
use serde_json::json;

use crate::error::Result;
use crate::model::{validate_config_key, InstalledFile, ReposFile};
use crate::output::{Outcome, Output};
use crate::resolve::Catalog;
use crate::store::{write_atomic, ReadState, Store};

pub fn run(store: &Store, out: &Output, fix: bool, dry_run: bool) -> Result<Outcome> {
    let apply = fix && !dry_run;
    let mut problems: Vec<String> = Vec::new();
    let mut fixes: Vec<String> = Vec::new();

    // 1. The data directory itself.
    if !store.root().is_dir() {
        let message = format!("data directory '{}' does not exist", store.root().display());
        if apply {
            store.ensure_root()?;
            fixes.push(format!(
                "created data directory '{}'",
                store.root().display()
            ));
        } else {
            problems.push(message);
            if fix {
                fixes.push(format!(
                    "would create data directory '{}'",
                    store.root().display()
                ));
            }
        }
    }

    // 2. The three state files.
    check_state_file::<ReposFile>(
        store,
        &store.repos_file(),
        "repositories.json",
        fix,
        apply,
        &mut problems,
        &mut fixes,
    )?;
    check_state_file::<InstalledFile>(
        store,
        &store.installed_file(),
        "installed.json",
        fix,
        apply,
        &mut problems,
        &mut fixes,
    )?;
    check_state_file::<std::collections::BTreeMap<String, String>>(
        store,
        &store.config_file(),
        "config.json",
        fix,
        apply,
        &mut problems,
        &mut fixes,
    )?;

    // 3. Repositories: each directory must exist and its index must parse.
    let repos = match store.load_repos() {
        Ok(file) => file,
        Err(e) => {
            problems.push(e.message().to_string());
            ReposFile::default()
        }
    };
    let mut catalog = Catalog::default();
    for (name, path) in &repos.repositories {
        if let Err(e) = catalog.add_repo(name, Path::new(path)) {
            problems.push(e.message().to_string());
        }
    }

    // 4. Installed state: parse errors reported above; orphans here.
    let installed = match store.load_installed() {
        Ok(file) => file,
        Err(e) => {
            problems.push(e.message().to_string());
            InstalledFile::default()
        }
    };
    for name in installed.packages.keys() {
        if !catalog.has(name) {
            problems.push(format!(
                "installed package '{name}' is orphaned: not available in any repository"
            ));
        }
    }

    // 5. Configuration keys must have valid names.
    if let Ok(values) = store.load_config() {
        for key in values.keys() {
            if let Err(e) = validate_config_key(key) {
                problems.push(e.message().to_string());
            }
        }
    }

    let ok = problems.is_empty();
    let mut human = Vec::new();
    for fixed in &fixes {
        human.push(format!("fixed: {fixed}"));
    }
    for problem in &problems {
        human.push(format!("problem: {problem}"));
    }
    if human.is_empty() {
        human.push("all checks passed".to_string());
    }
    out.diag("doctor finished");

    let code = if ok { 0 } else { 4 };
    Ok(Outcome::new(
        json!({ "ok": ok, "problems": problems, "fixes": fixes }),
        human,
    )
    .with_exit_code(code))
}

fn check_state_file<T>(
    store: &Store,
    path: &Path,
    label: &str,
    fix: bool,
    apply: bool,
    problems: &mut Vec<String>,
    fixes: &mut Vec<String>,
) -> Result<()>
where
    T: Serialize + DeserializeOwned + Default,
{
    match store.read_state::<T>(path) {
        ReadState::Missing => {
            if apply {
                write_atomic(path, &default_text::<T>())?;
                fixes.push(format!("created {label} with default contents"));
            } else {
                problems.push(format!("{label} is missing"));
                if fix {
                    fixes.push(format!("would create {label} with default contents"));
                }
            }
        }
        // An empty file is a safe default, not a problem.
        ReadState::Empty => {}
        ReadState::Malformed(reason) => problems.push(format!(
            "{label} is malformed: {reason} (fix it by hand; --fix never overwrites existing files)"
        )),
        ReadState::Ok(_) => {}
    }
    Ok(())
}

fn default_text<T: Serialize + Default>() -> String {
    let text = serde_json::to_string_pretty(&T::default()).expect("defaults serialize");
    format!("{text}\n")
}
