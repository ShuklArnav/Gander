//! `pkg repo add|remove|list`

use std::collections::BTreeSet;

use serde_json::json;

use crate::cli::RepoAction;
use crate::error::{PkgError, Result};
use crate::model::validate_name;
use crate::output::{Outcome, Output};
use crate::store::Store;

pub fn run(store: &Store, out: &Output, action: &RepoAction, dry_run: bool) -> Result<Outcome> {
    match action {
        RepoAction::Add { name, path } => add(store, out, name, path, dry_run),
        RepoAction::Remove { names } => remove(store, out, names, dry_run),
        RepoAction::List {} => list(store, out),
    }
}

fn add(
    store: &Store,
    out: &Output,
    name: &str,
    path: &std::path::Path,
    dry_run: bool,
) -> Result<Outcome> {
    validate_name("repository", name)?;
    if !path.is_dir() {
        return Err(PkgError::failure(format!(
            "repository directory not found: {}",
            path.display()
        )));
    }
    let mut file = store.load_repos()?;
    if file.repositories.contains_key(name) {
        return Err(PkgError::failure(format!(
            "repository '{name}' already exists"
        )));
    }
    let path_str = path.to_string_lossy().into_owned();
    if !dry_run {
        file.repositories.insert(name.to_string(), path_str.clone());
        store.ensure_root()?;
        store.save_repos(&file)?;
        out.diag("wrote repositories.json");
    }
    let verb = if dry_run {
        "would add repository"
    } else {
        "repository added"
    };
    Ok(Outcome::new(
        json!({ "added": { "name": name, "path": path_str } }),
        vec![format!("{verb} '{name}': {path_str}")],
    ))
}

fn remove(store: &Store, out: &Output, names: &[String], dry_run: bool) -> Result<Outcome> {
    for name in names {
        validate_name("repository", name)?;
    }
    let mut file = store.load_repos()?;
    // Validate everything before touching state (all-or-nothing).
    let unique: BTreeSet<&String> = names.iter().collect();
    for name in &unique {
        if !file.repositories.contains_key(*name) {
            return Err(PkgError::not_found(format!(
                "repository '{name}' is not configured"
            )));
        }
    }
    let mut human = Vec::new();
    let removed: Vec<&String> = unique.into_iter().collect();
    if !dry_run {
        for name in &removed {
            file.repositories.remove(*name);
        }
        store.ensure_root()?;
        store.save_repos(&file)?;
        out.diag("wrote repositories.json");
    }
    for name in &removed {
        let verb = if dry_run {
            "would remove repository"
        } else {
            "repository removed"
        };
        human.push(format!("{verb} '{name}'"));
    }
    Ok(Outcome::new(json!({ "removed": removed }), human))
}

fn list(store: &Store, out: &Output) -> Result<Outcome> {
    let file = store.load_repos()?;
    out.diag(&format!(
        "{} repositories configured",
        file.repositories.len()
    ));
    let entries: Vec<(String, String)> = file
        .repositories
        .iter()
        .map(|(name, path)| (name.clone(), path.clone()))
        .collect();
    let human = if entries.is_empty() {
        vec!["no repositories configured".to_string()]
    } else {
        entries
            .iter()
            .map(|(name, path)| format!("{name}: {path}"))
            .collect()
    };
    let json = json!({
        "repositories": entries
            .iter()
            .map(|(name, path)| json!({ "name": name, "path": path }))
            .collect::<Vec<_>>(),
    });
    Ok(Outcome::new(json, human))
}
