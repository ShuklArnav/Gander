//! Package catalog and dependency resolution.
//!
//! Rules (see README for the full contract):
//! * Constraints are semver requirement strings (`^1.0.0`, `>=1.0.0, <2.0.0`,
//!   `*`). A bare `1.2.3` in a manifest means caret semantics (semver crate).
//! * The highest available version satisfying all constraints seen so far is
//!   chosen greedily, in first-encounter order; there is **no backtracking**.
//!   A constraint that arrives later and conflicts with an earlier choice is
//!   a hard conflict.
//! * If the installed version already satisfies all constraints for a
//!   package, it is kept and its dependencies are not re-examined.
//! * Optional dependencies are recorded but never installed automatically.
//! * Any dependency cycle is an error.

use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::path::Path;

use semver::{Version, VersionReq};

use crate::error::{PkgError, Result};
use crate::model::{IndexFile, InstalledEntry, Package};

#[derive(Debug, Clone)]
pub struct Candidate {
    pub package: Package,
    pub repo: String,
}

/// All packages visible through the configured repositories.
#[derive(Debug, Default)]
pub struct Catalog {
    entries: BTreeMap<String, BTreeMap<Version, Candidate>>,
}

impl Catalog {
    pub fn load(repos: &BTreeMap<String, String>) -> Result<Catalog> {
        let mut catalog = Catalog::default();
        for (name, path) in repos {
            catalog.add_repo(name, Path::new(path))?;
        }
        Ok(catalog)
    }

    /// Merge one repository into the catalog. Repositories are visited in
    /// sorted name order, so the first repository wins when the same
    /// (name, version) appears more than once.
    pub fn add_repo(&mut self, repo: &str, dir: &Path) -> Result<()> {
        for package in load_index(repo, dir)? {
            self.entries
                .entry(package.name.clone())
                .or_default()
                .entry(package.version.clone())
                .or_insert_with(|| Candidate {
                    package,
                    repo: repo.to_string(),
                });
        }
        Ok(())
    }

    pub fn is_empty(&self) -> bool {
        self.entries.is_empty()
    }

    pub fn has(&self, name: &str) -> bool {
        self.entries.contains_key(name)
    }

    pub fn versions(&self, name: &str) -> Option<&BTreeMap<Version, Candidate>> {
        self.entries.get(name)
    }

    /// Package entries sorted by name, each sorted by version.
    pub fn names(&self) -> &BTreeMap<String, BTreeMap<Version, Candidate>> {
        &self.entries
    }

    /// Highest available version of `name` satisfying every requirement.
    pub fn best(&self, name: &str, reqs: &[VersionReq]) -> Option<&Candidate> {
        let versions = self.entries.get(name)?;
        versions
            .values()
            .rev()
            .find(|c| reqs.iter().all(|r| r.matches(&c.package.version)))
    }

    /// Newest available version strictly greater than `current`.
    pub fn newest_after(&self, name: &str, current: &Version) -> Option<Version> {
        self.entries
            .get(name)?
            .keys()
            .rev()
            .find(|v| *v > current)
            .cloned()
    }
}

fn load_index(repo: &str, dir: &Path) -> Result<Vec<Package>> {
    if !dir.is_dir() {
        return Err(PkgError::failure(format!(
            "repository '{repo}': directory not found: {}",
            dir.display()
        )));
    }
    let index = dir.join("index.json");
    let text = fs::read_to_string(&index).map_err(|e| {
        PkgError::failure(format!(
            "repository '{repo}': cannot read {}: {e}",
            index.display()
        ))
    })?;
    let file: IndexFile = serde_json::from_str(&text).map_err(|e| {
        PkgError::failure(format!("repository '{repo}': malformed index.json: {e}"))
    })?;
    for package in &file.packages {
        package
            .validate()
            .map_err(|m| PkgError::failure(format!("repository '{repo}': {m}")))?;
    }
    Ok(file.packages)
}

/// The any-version requirement `*`.
pub fn star_req() -> VersionReq {
    VersionReq::parse("*").expect("static requirement '*' always parses")
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ActionKind {
    Install,
    Upgrade,
    Downgrade,
    Keep,
}

#[derive(Debug, Clone)]
pub struct Action {
    pub kind: ActionKind,
    pub name: String,
    pub version: Version,
    pub from: Option<Version>,
    pub repo: Option<String>,
    pub package: Option<Package>,
}

/// A resolved set of actions, sorted by package name. `roots` are the
/// packages named on the command line.
#[derive(Debug, Default)]
pub struct Plan {
    pub roots: BTreeSet<String>,
    pub actions: Vec<Action>,
}

struct Locked {
    version: Version,
}

pub struct Resolver<'a> {
    catalog: &'a Catalog,
    installed: &'a BTreeMap<String, InstalledEntry>,
    /// Packages kept at their installed version (satisfy all constraints).
    kept: BTreeSet<String>,
    /// Packages pinned to a chosen available version.
    locked: BTreeMap<String, Locked>,
}

impl<'a> Resolver<'a> {
    pub fn new(
        catalog: &'a Catalog,
        installed: &'a BTreeMap<String, InstalledEntry>,
    ) -> Resolver<'a> {
        Resolver {
            catalog,
            installed,
            kept: BTreeSet::new(),
            locked: BTreeMap::new(),
        }
    }

    /// Require `name` to satisfy `req`, traversing required dependencies.
    pub fn require(&mut self, name: &str, req: &VersionReq) -> Result<()> {
        self.walk(name, req, &mut Vec::new())
    }

    fn walk(&mut self, name: &str, req: &VersionReq, path: &mut Vec<String>) -> Result<()> {
        let parent = path.last().map(String::as_str);
        if path.iter().any(|p| p == name) {
            let mut chain = path.clone();
            chain.push(name.to_string());
            return Err(PkgError::failure(format!(
                "circular dependency: {}",
                chain.join(" -> ")
            )));
        }
        if self.kept.contains(name) {
            let installed = &self.installed[name].version;
            if req.matches(installed) {
                return Ok(());
            }
            return Err(PkgError::failure(format!(
                "version conflict for '{name}': installed version {installed} is already kept and does not satisfy '{req}'{}",
                required_by(parent)
            )));
        }
        if let Some(locked) = self.locked.get(name) {
            if req.matches(&locked.version) {
                return Ok(());
            }
            return Err(PkgError::failure(format!(
                "version conflict for '{name}': version {} was selected for an earlier constraint but does not satisfy '{req}'{}",
                locked.version,
                required_by(parent)
            )));
        }
        if let Some(entry) = self.installed.get(name) {
            if req.matches(&entry.version) {
                self.kept.insert(name.to_string());
                return Ok(());
            }
        }
        let candidate = self
            .catalog
            .best(name, std::slice::from_ref(&req))
            .ok_or_else(|| self.missing(name, req, parent))?;
        let version = candidate.package.version.clone();
        let dependencies = candidate.package.dependencies.clone();
        self.locked.insert(
            name.to_string(),
            Locked {
                version: version.clone(),
            },
        );
        path.push(name.to_string());
        for (dep, req_str) in &dependencies {
            let dep_req = VersionReq::parse(req_str).map_err(|_| {
                PkgError::failure(format!(
                    "package '{name}' declares invalid constraint '{req_str}' for dependency '{dep}'"
                ))
            })?;
            self.walk(dep, &dep_req, path)?;
        }
        path.pop();
        Ok(())
    }

    fn missing(&self, name: &str, req: &VersionReq, parent: Option<&str>) -> PkgError {
        match self.catalog.versions(name) {
            Some(versions) if !versions.is_empty() => {
                let available = versions
                    .keys()
                    .map(|v| v.to_string())
                    .collect::<Vec<_>>()
                    .join(", ");
                PkgError::failure(format!(
                    "no version of '{name}' satisfies '{req}'{}; available versions: {available}",
                    required_by(parent)
                ))
            }
            _ => match parent {
                Some(parent) => PkgError::not_found(format!(
                    "missing dependency '{name}' (required by '{parent}'): not found in any repository"
                )),
                None => PkgError::not_found(format!("package '{name}' not found in any repository")),
            },
        }
    }

    /// Build the action list. Kept packages stay put; locked packages are
    /// installed, upgraded or downgraded to their pinned version.
    pub fn plan(self) -> Plan {
        let mut names: BTreeSet<&str> = BTreeSet::new();
        for name in &self.kept {
            names.insert(name.as_str());
        }
        for name in self.locked.keys() {
            names.insert(name.as_str());
        }
        let mut actions = Vec::new();
        for name in names {
            if self.kept.contains(name) {
                let version = self.installed[name].version.clone();
                actions.push(Action {
                    kind: ActionKind::Keep,
                    name: name.to_string(),
                    version,
                    from: None,
                    repo: None,
                    package: None,
                });
                continue;
            }
            let locked = &self.locked[name];
            let candidate = self
                .catalog
                .versions(name)
                .and_then(|versions| versions.get(&locked.version));
            let kind = match self.installed.get(name) {
                Some(entry) if entry.version < locked.version => ActionKind::Upgrade,
                Some(entry) if entry.version > locked.version => ActionKind::Downgrade,
                Some(_) => ActionKind::Keep,
                None => ActionKind::Install,
            };
            let from = self.installed.get(name).map(|e| e.version.clone());
            actions.push(Action {
                kind,
                name: name.to_string(),
                version: locked.version.clone(),
                from: if kind == ActionKind::Keep { None } else { from },
                repo: candidate.map(|c| c.repo.clone()),
                package: candidate.map(|c| c.package.clone()),
            });
        }
        Plan {
            roots: BTreeSet::new(),
            actions,
        }
    }
}

fn required_by(parent: Option<&str>) -> String {
    match parent {
        Some(parent) => format!(" (required by '{parent}')"),
        None => " (requested directly)".to_string(),
    }
}

/// After resolution, make sure the plan does not break any *installed*
/// package that is not itself being changed by the plan.
pub fn verify_against_installed(
    plan: &Plan,
    installed: &BTreeMap<String, InstalledEntry>,
) -> Result<()> {
    let changed: BTreeMap<&str, &Version> = plan
        .actions
        .iter()
        .filter(|a| a.kind != ActionKind::Keep)
        .map(|a| (a.name.as_str(), &a.version))
        .collect();
    let mut violations = Vec::new();
    for (owner, entry) in installed {
        if changed.contains_key(owner.as_str()) {
            // The owner itself is being changed; its new dependencies were
            // resolved together with the plan.
            continue;
        }
        for (dep, req_str) in &entry.dependencies {
            let Some(target) = changed.get(dep.as_str()) else {
                continue;
            };
            match VersionReq::parse(req_str) {
                Ok(req) if !req.matches(*target) => violations.push(format!(
                    "package '{owner}' requires '{dep} {req_str}', but this operation would set '{dep}' to {target}"
                )),
                Ok(_) => {}
                Err(_) => violations.push(format!(
                    "package '{owner}' records an invalid constraint '{req_str}' for '{dep}'"
                )),
            }
        }
    }
    if violations.is_empty() {
        Ok(())
    } else {
        Err(PkgError::failure(format!(
            "dependency conflict: {}",
            violations.join("; ")
        )))
    }
}

/// An exact-pin requirement `=x.y.z` (semver 1.x has no `VersionReq::exact`).
pub fn exact_req(version: &Version) -> VersionReq {
    VersionReq::parse(&format!("={version}")).expect("pinned version always parses")
}
