//! `pkg install`

use std::collections::BTreeSet;

use crate::commands::{apply_plan, plan_changes_anything, plan_outcome};
use crate::error::{PkgError, Result};
use crate::model::{parse_version, validate_name};
use crate::output::{Outcome, Output};
use crate::resolve::{exact_req, star_req, verify_against_installed, Catalog, Resolver};
use crate::store::Store;

pub fn run(
    store: &Store,
    out: &Output,
    names: &[String],
    version: Option<&str>,
    dry_run: bool,
) -> Result<Outcome> {
    for name in names {
        validate_name("package", name)?;
    }
    // `--version` pins one package exactly; a bare `1.2.3` is caret
    // semantics in manifests, but on the CLI users mean "exactly this".
    let root_req = match version {
        Some(v) => {
            if names.len() != 1 {
                return Err(PkgError::usage(
                    "--version requires exactly one package name",
                ));
            }
            exact_req(&parse_version(v)?)
        }
        None => star_req(),
    };

    let repos = store.load_repos()?;
    out.diag(&format!("loaded {} repositories", repos.repositories.len()));
    let catalog = Catalog::load(&repos.repositories)?;
    let mut installed_file = store.load_installed()?;

    let mut resolver = Resolver::new(&catalog, &installed_file.packages);
    let mut roots = BTreeSet::new();
    for name in names {
        out.diag(&format!("requiring {name} {root_req}"));
        resolver.require(name, &root_req)?;
        roots.insert(name.clone());
    }
    let mut plan = resolver.plan();
    plan.roots = roots;
    verify_against_installed(&plan, &installed_file.packages)?;

    if !dry_run && plan_changes_anything(&plan) {
        apply_plan(&mut installed_file.packages, &plan);
        store.ensure_root()?;
        store.save_installed(&installed_file)?;
        out.diag("wrote installed.json");
    } else if dry_run {
        out.diag("dry run: no state was changed");
    }

    Ok(plan_outcome(out, &plan, dry_run, "already installed"))
}
