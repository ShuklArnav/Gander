//! `pkg search` and `pkg info`

use serde_json::json;

use crate::error::{PkgError, Result};
use crate::model::validate_name;
use crate::output::{Outcome, Output};
use crate::resolve::Catalog;
use crate::store::Store;

pub fn search(store: &Store, out: &Output, query: &str) -> Result<Outcome> {
    let repos = store.load_repos()?;
    let catalog = Catalog::load(&repos.repositories)?;
    out.diag(&format!(
        "searching {} repositories for '{query}'",
        repos.repositories.len()
    ));

    let needle = query.to_lowercase();
    let mut hits: Vec<(String, String, String, Vec<String>)> = Vec::new();
    for (name, versions) in catalog.names() {
        let latest = versions
            .values()
            .next_back()
            .expect("non-empty version map");
        let description = latest.package.description.clone();
        let name_match = name.to_lowercase().contains(&needle);
        let desc_match = description.to_lowercase().contains(&needle);
        if !name_match && !desc_match {
            continue;
        }
        let repos_of: Vec<String> = versions
            .values()
            .map(|c| c.repo.clone())
            .collect::<std::collections::BTreeSet<_>>()
            .into_iter()
            .collect();
        hits.push((
            name.clone(),
            latest.package.version.to_string(),
            description,
            repos_of,
        ));
    }

    let human = if hits.is_empty() {
        vec![format!("no packages matching '{query}'")]
    } else {
        hits.iter()
            .map(|(name, version, description, repos)| {
                let mut parts = vec![format!("{name} {version}")];
                if !description.is_empty() {
                    parts.push(format!("- {description}"));
                }
                parts.push(format!("(repos: {})", repos.join(", ")));
                parts.join(" ")
            })
            .collect()
    };
    let json_hits: Vec<_> = hits
        .iter()
        .map(|(name, version, description, repos)| {
            json!({
                "name": name,
                "version": version,
                "description": description,
                "repos": repos,
            })
        })
        .collect();
    Ok(Outcome::new(
        json!({ "query": query, "results": json_hits }),
        human,
    ))
}

pub fn info(store: &Store, out: &Output, name: &str) -> Result<Outcome> {
    validate_name("package", name)?;
    out.diag(&format!("info: '{name}'"));
    let repos = store.load_repos()?;
    let catalog = Catalog::load(&repos.repositories)?;
    let installed_file = store.load_installed()?;
    let installed = installed_file.packages.get(name);
    let versions = catalog.versions(name);
    if installed.is_none() && versions.is_none() {
        return Err(PkgError::not_found(format!(
            "package '{name}' not found in any repository"
        )));
    }

    let latest = versions.and_then(|v| v.values().next_back());
    // Reference manifest used for description/dependencies: the newest
    // available version, or the installed one for orphaned packages.
    let (description, dependencies, optional) = match latest {
        Some(candidate) => (
            candidate.package.description.clone(),
            candidate.package.dependencies.clone(),
            candidate.package.optional_dependencies.clone(),
        ),
        None => match installed {
            Some(entry) => (
                String::new(),
                entry.dependencies.clone(),
                entry.optional_dependencies.clone(),
            ),
            None => unreachable!("at least one of latest/installed exists"),
        },
    };

    let available: Vec<(String, String)> = versions
        .map(|v| {
            v.iter()
                .map(|(version, candidate)| (version.to_string(), candidate.repo.clone()))
                .collect()
        })
        .unwrap_or_default();

    let mut human = vec![format!("name: {name}")];
    if !description.is_empty() {
        human.push(format!("description: {description}"));
    }
    if let Some(latest) = latest {
        human.push(format!("latest: {}", latest.package.version));
    }
    if let Some(entry) = installed {
        human.push(format!("installed: {}", entry.version));
    }
    if !available.is_empty() {
        let list = available
            .iter()
            .map(|(version, repo)| format!("{version} ({repo})"))
            .collect::<Vec<_>>()
            .join(", ");
        human.push(format!("available: {list}"));
    }
    if !dependencies.is_empty() {
        let list = dependencies
            .iter()
            .map(|(dep, req)| format!("{dep} {req}"))
            .collect::<Vec<_>>()
            .join(", ");
        human.push(format!("dependencies: {list}"));
    }
    if !optional.is_empty() {
        let list = optional
            .iter()
            .map(|(dep, req)| format!("{dep} {req}"))
            .collect::<Vec<_>>()
            .join(", ");
        human.push(format!("optional dependencies: {list}"));
    }

    let json = json!({
        "name": name,
        "description": description,
        "latest": latest.map(|c| c.package.version.to_string()),
        "installed": installed.map(|e| e.version.to_string()),
        "available": available
            .iter()
            .map(|(version, repo)| json!({ "version": version, "repo": repo }))
            .collect::<Vec<_>>(),
        "dependencies": dependencies,
        "optional_dependencies": optional,
    });
    Ok(Outcome::new(json, human))
}
