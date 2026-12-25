//! End-to-end CLI tests. Every test runs the real binary against a temporary
//! data directory (via the global `--data-dir` flag) and temporary repository
//! directories. No test touches the user's real configuration, and no test
//! needs network access.

use assert_cmd::Command;
use predicates::prelude::*;
use serde_json::{json, Value};
use std::path::{Path, PathBuf};
use tempfile::{tempdir, TempDir};

// ---------------------------------------------------------------- helpers

fn pkg(data_dir: &Path, args: &[&str]) -> Command {
    let mut cmd = Command::cargo_bin("pkg").unwrap();
    cmd.arg("--data-dir").arg(data_dir).args(args);
    cmd
}

fn pkg_env(env_var: &str, data_dir: &Path, args: &[&str]) -> Command {
    let mut cmd = Command::cargo_bin("pkg").unwrap();
    cmd.env(env_var, data_dir).args(args);
    cmd
}

/// A fresh environment: one empty data directory and one repository
/// directory pre-populated with the deterministic fixture catalog.
struct Env {
    data: TempDir,
    repo: TempDir,
}

fn env() -> Env {
    let data = tempdir().unwrap();
    let repo = tempdir().unwrap();
    write_repo(repo.path(), fixture_packages());
    Env { data, repo }
}

impl Env {
    fn register(&self, name: &str) {
        pkg(self.data.path(), &["repo", "add", name, &self.repo_str()])
            .assert()
            .success();
    }

    fn register_named(&self, name: &str, dir: &Path) {
        let dir = dir.to_string_lossy().into_owned();
        pkg(self.data.path(), &["repo", "add", name, &dir])
            .assert()
            .success();
    }

    fn repo_str(&self) -> String {
        self.repo.path().to_string_lossy().into_owned()
    }
}

fn fixture_packages() -> Vec<Value> {
    vec![
        pkgj("base", "1.0.0", "Base utilities", json!({})),
        pkgj("base", "1.1.0", "Base utilities", json!({})),
        pkgj("base", "2.0.0", "Base utilities", json!({})),
        pkgj("liba", "1.0.0", "Library A", json!({"base": "^1.0.0"})),
        pkgj("libb", "1.0.0", "Library B", json!({"base": "^2.0.0"})),
        json!({
            "name": "toolkit",
            "version": "1.0.0",
            "description": "Toolkit",
            "dependencies": {"base": "*"},
            "optional-dependencies": {"extra": "^1.0.0"},
        }),
        pkgj("extra", "1.0.0", "Extra bits", json!({})),
        pkgj(
            "broken",
            "1.0.0",
            "Broken package",
            json!({"ghost": ">=1.0.0"}),
        ),
        pkgj("cyc-a", "1.0.0", "Cycle A", json!({"cyc-b": "*"})),
        pkgj("cyc-b", "1.0.0", "Cycle B", json!({"cyc-a": "*"})),
        pkgj("café-ui", "1.0.0", "Café UI toolkit", json!({})),
    ]
}

fn pkgj(name: &str, version: &str, description: &str, deps: Value) -> Value {
    json!({
        "name": name,
        "version": version,
        "description": description,
        "dependencies": deps,
    })
}

fn write_repo(dir: &Path, packages: Vec<Value>) {
    std::fs::create_dir_all(dir).unwrap();
    std::fs::write(
        dir.join("index.json"),
        json!({"packages": packages}).to_string(),
    )
    .unwrap();
}

/// Parse installed.json (or return the empty default when absent).
fn installed(data: &Path) -> Value {
    match std::fs::read_to_string(data.join("installed.json")) {
        Ok(text) => serde_json::from_str(&text).unwrap(),
        Err(_) => json!({"packages": {}}),
    }
}

fn installed_version(data: &Path, name: &str) -> Option<String> {
    installed(data)["packages"][name]["version"]
        .as_str()
        .map(str::to_string)
}

/// Run a command expecting success, return stdout parsed as JSON.
fn ok_json(data: &Path, args: &[&str]) -> Value {
    let output = pkg(data, args).assert().success().get_output().clone();
    serde_json::from_slice(&output.stdout).expect("stdout is valid JSON")
}

// ------------------------------------------------------------------ repo

#[test]
fn repo_add_list_remove_roundtrip() {
    let e = env();
    let mut cmd = pkg(e.data.path(), &["repo", "add", "main", &e.repo_str()]);
    cmd.assert()
        .success()
        .stdout(predicate::str::contains("repository added 'main'"));

    pkg(e.data.path(), &["repo", "list"])
        .assert()
        .success()
        .stdout(format!("main: {}\n", e.repo_str()));

    // Duplicate add fails without breaking anything.
    pkg(e.data.path(), &["repo", "add", "main", &e.repo_str()])
        .assert()
        .failure()
        .code(4)
        .stderr(predicate::str::contains("repository 'main' already exists"));

    pkg(e.data.path(), &["repo", "remove", "main"])
        .assert()
        .success()
        .stdout("repository removed 'main'\n");

    pkg(e.data.path(), &["repo", "list"])
        .assert()
        .success()
        .stdout("no repositories configured\n");
}

#[test]
fn repo_add_requires_existing_directory() {
    let e = env();
    let missing = e.data.path().join("no such repo");
    pkg(
        e.data.path(),
        &["repo", "add", "main", &missing.to_string_lossy()],
    )
    .assert()
    .failure()
    .code(4)
    .stderr(predicate::str::contains("repository directory not found"));
}

#[test]
fn repo_remove_unknown_fails() {
    let e = env();
    pkg(e.data.path(), &["repo", "remove", "ghost"])
        .assert()
        .failure()
        .code(3)
        .stderr(predicate::str::contains(
            "repository 'ghost' is not configured",
        ));
}

#[test]
fn repo_remove_multiple_and_all_or_nothing() {
    let e = env();
    let other = tempdir().unwrap();
    write_repo(other.path(), vec![]);
    e.register("main");
    e.register_named("other", other.path());
    // 'unknown' is not configured: nothing is removed.
    pkg(e.data.path(), &["repo", "remove", "main", "unknown"])
        .assert()
        .failure()
        .code(3);
    pkg(e.data.path(), &["repo", "list"])
        .assert()
        .success()
        .stdout(predicate::str::contains("main"));
    // Both names valid: both go, in sorted order.
    pkg(e.data.path(), &["repo", "remove", "other", "main"])
        .assert()
        .success()
        .stdout("repository removed 'main'\nrepository removed 'other'\n");
}

#[test]
fn repo_path_with_spaces_and_unicode() {
    let e = env();
    let fancy = tempdir().unwrap();
    let fancy_repo = fancy.path().join("my répo dir");
    write_repo(&fancy_repo, vec![pkgj("solo", "1.0.0", "Solo", json!({}))]);
    let path_str = fancy_repo.to_string_lossy().into_owned();
    pkg(e.data.path(), &["repo", "add", "main", &path_str])
        .assert()
        .success();
    pkg(e.data.path(), &["install", "solo"])
        .assert()
        .success()
        .stdout("install solo 1.0.0 (from main)\n");
}

#[test]
fn repo_priority_first_sorted_name_wins() {
    let e = env();
    let second = tempdir().unwrap();
    // 'zeta' is registered first, but 'alpha' sorts first and must win.
    write_repo(
        second.path(),
        vec![pkgj("solo", "1.0.0", "From second", json!({}))],
    );
    e.register_named("zeta", e.repo.path());
    e.register_named("alpha", second.path());
    let out = ok_json(e.data.path(), &["--json", "info", "solo"]);
    assert_eq!(out["available"][0]["repo"], "alpha");
}

#[test]
fn repo_directory_disappears_is_reported() {
    let e = env();
    e.register("main");
    let out = ok_json(e.data.path(), &["--json", "search", "base"]);
    assert!(!out["results"].as_array().unwrap().is_empty());
    std::fs::remove_dir_all(e.repo.path()).unwrap();
    pkg(e.data.path(), &["search", "base"])
        .assert()
        .failure()
        .code(4)
        .stderr(predicate::str::contains("directory not found"));
}

// ---------------------------------------------------------------- search

#[test]
fn search_matches_name_and_description_sorted() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["search", "toolkit"])
        .assert()
        .success()
        .stdout(
            "café-ui 1.0.0 - Café UI toolkit (repos: main)\ntoolkit 1.0.0 - Toolkit (repos: main)\n",
        );
}

#[test]
fn search_empty_query_lists_everything_deterministically() {
    let e = env();
    e.register("main");
    let out = ok_json(e.data.path(), &["--json", "search", ""]);
    let names: Vec<&str> = out["results"]
        .as_array()
        .unwrap()
        .iter()
        .map(|r| r["name"].as_str().unwrap())
        .collect();
    assert_eq!(
        names,
        vec!["base", "broken", "café-ui", "cyc-a", "cyc-b", "extra", "liba", "libb", "toolkit"]
    );
    // Deterministic ordering: two runs produce identical bytes.
    let a = pkg(e.data.path(), &["search", ""]).assert().success();
    let b = pkg(e.data.path(), &["search", ""]).assert().success();
    assert_eq!(a.get_output().stdout, b.get_output().stdout);
}

#[test]
fn search_case_insensitive_and_unicode() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["search", "LIB"])
        .assert()
        .success()
        .stdout("liba 1.0.0 - Library A (repos: main)\nlibb 1.0.0 - Library B (repos: main)\n");
    pkg(e.data.path(), &["search", "café"])
        .assert()
        .success()
        .stdout("café-ui 1.0.0 - Café UI toolkit (repos: main)\n");
}

#[test]
fn search_no_match_is_success_with_empty_results() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["search", "zebra"])
        .assert()
        .success()
        .code(0)
        .stdout("no packages matching 'zebra'\n");
    let out = ok_json(e.data.path(), &["--json", "search", "zebra"]);
    assert_eq!(out["results"].as_array().unwrap().len(), 0);
}

// --------------------------------------------------------------- install

#[test]
fn install_defaults_to_latest() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["install", "base"])
        .assert()
        .success()
        .stdout("install base 2.0.0 (from main)\n");
    assert_eq!(
        installed_version(e.data.path(), "base").as_deref(),
        Some("2.0.0")
    );
}

#[test]
fn install_pins_exact_version() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["install", "base", "--version", "1.0.0"])
        .assert()
        .success()
        .stdout("install base 1.0.0 (from main)\n");
    assert_eq!(
        installed_version(e.data.path(), "base").as_deref(),
        Some("1.0.0")
    );
}

#[test]
fn install_resolves_dependencies_respecting_constraints() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["install", "liba"])
        .assert()
        .success()
        .stdout("install base 1.1.0 (from main)\ninstall liba 1.0.0 (from main)\n");
    // ^1.0.0 must NOT pick base 2.0.0.
    assert_eq!(
        installed_version(e.data.path(), "base").as_deref(),
        Some("1.1.0")
    );
}

#[test]
fn install_multiple_packages() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["install", "base", "extra"])
        .assert()
        .success()
        .stdout("install base 2.0.0 (from main)\ninstall extra 1.0.0 (from main)\n");
    assert!(installed(e.data.path())["packages"]["extra"].is_object());
}

#[test]
fn install_optional_dependencies_are_not_installed() {
    let e = env();
    e.register("main");
    let out = ok_json(e.data.path(), &["--json", "install", "toolkit"]);
    let names: Vec<&str> = out["actions"]
        .as_array()
        .unwrap()
        .iter()
        .map(|a| a["name"].as_str().unwrap())
        .collect();
    assert_eq!(names, vec!["base", "toolkit"]);
    assert!(installed(e.data.path())["packages"]["extra"].is_null());
}

#[test]
fn install_unknown_package_exits_three() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["install", "nope"])
        .assert()
        .failure()
        .code(3)
        .stderr(predicate::str::contains(
            "package 'nope' not found in any repository",
        ));
    // Nothing was written.
    assert!(!e.data.path().join("installed.json").exists());
}

#[test]
fn install_unknown_package_without_any_repo() {
    let e = env();
    pkg(e.data.path(), &["install", "base"])
        .assert()
        .failure()
        .code(3);
}

#[test]
fn install_missing_dependency_is_not_found() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["install", "broken"])
        .assert()
        .failure()
        .code(3)
        .stderr(predicate::str::contains(
            "missing dependency 'ghost' (required by 'broken')",
        ));
}

#[test]
fn install_circular_dependency_fails() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["install", "cyc-a"])
        .assert()
        .failure()
        .code(4)
        .stderr(predicate::str::contains(
            "circular dependency: cyc-a -> cyc-b -> cyc-a",
        ));
}

#[test]
fn install_conflicting_constraints_fail_atomically() {
    let e = env();
    e.register("main");
    // liba needs base ^1.0.0, libb needs base ^2.0.0: unsatisfiable together.
    pkg(e.data.path(), &["install", "liba", "libb"])
        .assert()
        .failure()
        .code(4)
        .stderr(predicate::str::contains("version conflict for 'base'"));
    // All-or-nothing: nothing was installed.
    assert!(!e.data.path().join("installed.json").exists());
}

#[test]
fn install_would_break_already_installed_package() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["install", "liba"]).assert().success();
    // Now libb wants base ^2.0.0, but installed liba needs base ^1.0.0.
    pkg(e.data.path(), &["install", "libb"])
        .assert()
        .failure()
        .code(4)
        .stderr(predicate::str::contains(
            "package 'liba' requires 'base ^1.0.0'",
        ));
    assert_eq!(
        installed_version(e.data.path(), "base").as_deref(),
        Some("1.1.0")
    );
}

#[test]
fn install_unsatisfiable_version() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["install", "base", "--version", "9.9.9"])
        .assert()
        .failure()
        .code(4)
        .stderr(predicate::str::contains(
            "no version of 'base' satisfies '=9.9.9'",
        ));
}

#[test]
fn install_invalid_version_is_usage_error() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["install", "base", "--version", "1.2"])
        .assert()
        .failure()
        .code(2)
        .stderr(predicate::str::contains("invalid version '1.2'"));
}

#[test]
fn install_version_requires_single_name() {
    let e = env();
    e.register("main");
    pkg(
        e.data.path(),
        &["install", "base", "extra", "--version", "1.0.0"],
    )
    .assert()
    .failure()
    .code(2)
    .stderr(predicate::str::contains(
        "--version requires exactly one package name",
    ));
}

#[test]
fn install_invalid_package_name_is_usage_error() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["install", "bad name"])
        .assert()
        .failure()
        .code(2)
        .stderr(predicate::str::contains("invalid package name 'bad name'"));
}

#[test]
fn install_already_installed_is_keep() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["install", "base", "--version", "1.0.0"])
        .assert()
        .success();
    pkg(e.data.path(), &["install", "base", "--version", "1.0.0"])
        .assert()
        .success()
        .code(0)
        .stdout("base 1.0.0 already installed\n");
}

#[test]
fn install_explicit_version_can_downgrade() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["install", "base", "--version", "1.1.0"])
        .assert()
        .success();
    pkg(e.data.path(), &["install", "base", "--version", "1.0.0"])
        .assert()
        .success()
        .stdout("downgrade base 1.1.0 -> 1.0.0 (from main)\n");
    assert_eq!(
        installed_version(e.data.path(), "base").as_deref(),
        Some("1.0.0")
    );
}

#[test]
fn install_unicode_package_name() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["install", "café-ui"])
        .assert()
        .success()
        .stdout("install café-ui 1.0.0 (from main)\n");
}

#[test]
fn install_dry_run_changes_nothing() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["install", "liba", "--dry-run"])
        .assert()
        .success()
        .stdout("would install base 1.1.0 (from main)\nwould install liba 1.0.0 (from main)\n");
    assert!(!e.data.path().join("installed.json").exists());

    // Dry run on existing state leaves the file byte-identical.
    pkg(e.data.path(), &["install", "base"]).assert().success();
    let before = std::fs::read(e.data.path().join("installed.json")).unwrap();
    pkg(e.data.path(), &["install", "extra", "--dry-run"])
        .assert()
        .success();
    let after = std::fs::read(e.data.path().join("installed.json")).unwrap();
    assert_eq!(before, after);
}

#[test]
fn install_json_output_is_valid_json() {
    let e = env();
    e.register("main");
    let out = ok_json(e.data.path(), &["--json", "install", "liba"]);
    assert_eq!(out["dry_run"], json!(false));
    let actions = out["actions"].as_array().unwrap();
    assert_eq!(actions.len(), 2);
    assert_eq!(actions[0]["name"], "base");
    assert_eq!(actions[0]["version"], "1.1.0");
    assert_eq!(actions[1]["name"], "liba");

    // --verbose --json keeps stdout pure JSON (diagnostics go to stderr).
    let output = pkg(e.data.path(), &["--json", "--verbose", "install", "extra"])
        .assert()
        .success();
    serde_json::from_slice::<Value>(&output.get_output().stdout).unwrap();
    assert!(output.get_output().stderr.starts_with(b"[verbose]"));
}

#[test]
fn install_json_output_deterministic() {
    let e = env();
    e.register("main");
    let dir2 = tempdir().unwrap();
    let first = pkg(e.data.path(), &["--json", "install", "liba"])
        .assert()
        .success();
    pkg(dir2.path(), &["repo", "add", "main", &e.repo_str()])
        .assert()
        .success();
    let second = pkg(dir2.path(), &["--json", "install", "liba"])
        .assert()
        .success();
    // Only the data-dir path (none here) may differ; the action lists match.
    assert_eq!(first.get_output().stdout, second.get_output().stdout);
}

// ---------------------------------------------------------------- remove

#[test]
fn remove_not_installed_fails() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["remove", "base"])
        .assert()
        .failure()
        .code(3)
        .stderr(predicate::str::contains("package 'base' is not installed"));
}

#[test]
fn remove_blocked_by_dependent_then_cascade() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["install", "liba"]).assert().success();

    pkg(e.data.path(), &["remove", "base"])
        .assert()
        .failure()
        .code(4)
        .stderr(predicate::str::contains(
            "cannot remove 'base': installed package(s) depend on it: liba (use --cascade",
        ));

    pkg(e.data.path(), &["remove", "base", "--cascade"])
        .assert()
        .success()
        .stdout("remove base 1.1.0\nremove liba 1.0.0\n");
    assert_eq!(
        installed(e.data.path())["packages"]
            .as_object()
            .unwrap()
            .len(),
        0
    );
}

#[test]
fn remove_dependent_frees_target() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["install", "liba"]).assert().success();
    pkg(e.data.path(), &["remove", "liba"])
        .assert()
        .success()
        .stdout("remove liba 1.0.0\n");
    pkg(e.data.path(), &["remove", "base"])
        .assert()
        .success()
        .stdout("remove base 1.1.0\n");
}

#[test]
fn remove_multiple_names_all_or_nothing() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["install", "base"]).assert().success();
    pkg(e.data.path(), &["remove", "base", "ghost"])
        .assert()
        .failure()
        .code(3);
    assert_eq!(
        installed_version(e.data.path(), "base").as_deref(),
        Some("2.0.0")
    );
    pkg(e.data.path(), &["remove", "base", "base"])
        .assert()
        .success()
        .stdout("remove base 2.0.0\n");
}

#[test]
fn remove_dry_run_changes_nothing() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["install", "base"]).assert().success();
    let before = std::fs::read(e.data.path().join("installed.json")).unwrap();
    pkg(e.data.path(), &["remove", "base", "--dry-run"])
        .assert()
        .success()
        .stdout("would remove base 2.0.0\n");
    let after = std::fs::read(e.data.path().join("installed.json")).unwrap();
    assert_eq!(before, after);
}

// ---------------------------------------------------------------- update

#[test]
fn update_upgrades_installed_package() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["install", "base", "--version", "1.0.0"])
        .assert()
        .success();
    pkg(e.data.path(), &["update", "base"])
        .assert()
        .success()
        .stdout("upgrade base 1.0.0 -> 2.0.0 (from main)\n");
    assert_eq!(
        installed_version(e.data.path(), "base").as_deref(),
        Some("2.0.0")
    );
}

#[test]
fn update_up_to_date_and_no_targets() {
    let e = env();
    e.register("main");
    // Nothing installed yet.
    pkg(e.data.path(), &["update"])
        .assert()
        .success()
        .stdout("no installed packages\n");
    pkg(e.data.path(), &["install", "extra"]).assert().success();
    pkg(e.data.path(), &["update"])
        .assert()
        .success()
        .stdout("extra 1.0.0 up to date\n");
}

#[test]
fn update_all_processes_sorted_and_all_or_nothing() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["install", "base", "--version", "1.0.0"])
        .assert()
        .success();
    pkg(e.data.path(), &["install", "extra", "--version", "1.0.0"])
        .assert()
        .success();
    // extra has no newer version, base has one.
    pkg(e.data.path(), &["update"])
        .assert()
        .success()
        .stdout("upgrade base 1.0.0 -> 2.0.0 (from main)\nextra 1.0.0 up to date\n");
}

#[test]
fn update_respects_installed_dependents() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["install", "liba"]).assert().success();
    // base 2.0.0 would violate liba's ^1.0.0 constraint.
    pkg(e.data.path(), &["update", "base"])
        .assert()
        .failure()
        .code(4)
        .stderr(predicate::str::contains(
            "package 'liba' requires 'base ^1.0.0'",
        ));
    assert_eq!(
        installed_version(e.data.path(), "base").as_deref(),
        Some("1.1.0")
    );
    // All-or-nothing: `pkg update` with no names would hit the same conflict
    // and must leave state unchanged.
    pkg(e.data.path(), &["update"])
        .assert()
        .failure()
        .code(4)
        .stderr(predicate::str::contains(
            "package 'liba' requires 'base ^1.0.0'",
        ));
    assert_eq!(
        installed_version(e.data.path(), "base").as_deref(),
        Some("1.1.0")
    );
}

#[test]
fn update_unknown_and_uninstalled_names() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["update", "base"])
        .assert()
        .failure()
        .code(3)
        .stderr(predicate::str::contains("package 'base' is not installed"));
}

#[test]
fn update_dry_run_and_json() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["install", "base", "--version", "1.0.0"])
        .assert()
        .success();
    pkg(e.data.path(), &["update", "base", "--dry-run"])
        .assert()
        .success()
        .stdout("would upgrade base 1.0.0 -> 2.0.0 (from main)\n");
    assert_eq!(
        installed_version(e.data.path(), "base").as_deref(),
        Some("1.0.0")
    );
    let out = ok_json(e.data.path(), &["--json", "update", "base"]);
    assert_eq!(out["dry_run"], json!(false));
    assert_eq!(out["actions"][0]["action"], "upgrade");
    assert_eq!(out["actions"][0]["to"], "2.0.0");
}

// ------------------------------------------------------------------ info

#[test]
fn info_shows_available_and_installed() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["install", "base", "--version", "1.0.0"])
        .assert()
        .success();
    pkg(e.data.path(), &["info", "base"])
        .assert()
        .success()
        .stdout(
            "name: base\ndescription: Base utilities\nlatest: 2.0.0\ninstalled: 1.0.0\navailable: 1.0.0 (main), 1.1.0 (main), 2.0.0 (main)\n",
        );
    pkg(e.data.path(), &["info", "liba"])
        .assert()
        .success()
        .stdout(predicate::str::contains("dependencies: base ^1.0.0"));
    pkg(e.data.path(), &["info", "toolkit"])
        .assert()
        .success()
        .stdout(predicate::str::contains(
            "optional dependencies: extra ^1.0.0",
        ));
}

#[test]
fn info_unknown_package() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["info", "nope"])
        .assert()
        .failure()
        .code(3)
        .stderr(predicate::str::contains(
            "package 'nope' not found in any repository",
        ));
}

#[test]
fn info_orphaned_installed_package_still_shows() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["install", "base", "--version", "1.0.0"])
        .assert()
        .success();
    pkg(e.data.path(), &["repo", "remove", "main"])
        .assert()
        .success();
    pkg(e.data.path(), &["info", "base"])
        .assert()
        .success()
        .stdout("name: base\ninstalled: 1.0.0\n");
}

// ---------------------------------------------------------------- config

#[test]
fn config_set_get_unset_roundtrip() {
    let e = env();
    pkg(e.data.path(), &["config", "set", "color", "always"])
        .assert()
        .success()
        .stdout("set color = always\n");
    pkg(e.data.path(), &["config", "get", "color"])
        .assert()
        .success()
        .stdout("always\n");
    pkg(e.data.path(), &["config", "unset", "color"])
        .assert()
        .success()
        .stdout("unset color\n");
    pkg(e.data.path(), &["config", "get", "color"])
        .assert()
        .failure()
        .code(3)
        .stderr(predicate::str::contains(
            "configuration key 'color' is not set",
        ));
}

#[test]
fn config_validates_keys() {
    let e = env();
    pkg(e.data.path(), &["config", "set", "Bad Key", "x"])
        .assert()
        .failure()
        .code(2)
        .stderr(predicate::str::contains(
            "invalid configuration key 'Bad Key'",
        ));
    pkg(e.data.path(), &["config", "get", "2x"])
        .assert()
        .failure()
        .code(2);
    pkg(e.data.path(), &["config", "unset", "UPPER"])
        .assert()
        .failure()
        .code(2);
}

#[test]
fn config_dry_run_writes_nothing() {
    let e = env();
    pkg(
        e.data.path(),
        &["config", "set", "color", "always", "--dry-run"],
    )
    .assert()
    .success()
    .stdout("would set color = always\n");
    assert!(!e.data.path().join("config.json").exists());
    pkg(e.data.path(), &["config", "get", "color"])
        .assert()
        .failure()
        .code(3);
}

#[test]
fn config_malformed_file_is_failure() {
    let e = env();
    std::fs::create_dir_all(e.data.path()).unwrap();
    std::fs::write(e.data.path().join("config.json"), "{not json").unwrap();
    pkg(e.data.path(), &["config", "get", "color"])
        .assert()
        .failure()
        .code(4)
        .stderr(predicate::str::contains("malformed file"));
}

#[test]
fn config_empty_file_falls_back_to_defaults() {
    let e = env();
    std::fs::create_dir_all(e.data.path()).unwrap();
    std::fs::write(e.data.path().join("config.json"), "   \n").unwrap();
    // An empty config is a safe default (unset), not an error.
    pkg(e.data.path(), &["config", "get", "color"])
        .assert()
        .failure()
        .code(3);
    pkg(e.data.path(), &["config", "set", "color", "never"])
        .assert()
        .success();
}

#[test]
fn config_partially_populated_file() {
    let e = env();
    std::fs::create_dir_all(e.data.path()).unwrap();
    std::fs::write(e.data.path().join("config.json"), r#"{ "color": "auto" }"#).unwrap();
    pkg(e.data.path(), &["config", "get", "color"])
        .assert()
        .success()
        .stdout("auto\n");
    pkg(e.data.path(), &["config", "set", "other", "1"])
        .assert()
        .success();
    pkg(e.data.path(), &["config", "get", "color"])
        .assert()
        .success()
        .stdout("auto\n");
}

// ---------------------------------------------------------------- doctor

#[test]
fn doctor_reports_and_fixes_missing_everything() {
    let e = env();
    let fresh = e.data.path().join("fresh").join("dir");
    pkg(&fresh, &["doctor"])
        .assert()
        .failure()
        .code(4)
        .stdout(predicate::str::contains("problem: data directory"))
        .stdout(predicate::str::contains(
            "problem: installed.json is missing",
        ));

    pkg(&fresh, &["doctor", "--fix"])
        .assert()
        .success()
        .code(0)
        .stdout(predicate::str::contains("fixed: created data directory"))
        .stdout(predicate::str::contains("fixed: created installed.json"));

    for file in ["repositories.json", "installed.json", "config.json"] {
        assert!(fresh.join(file).exists(), "missing {file}");
    }
    pkg(&fresh, &["doctor"])
        .assert()
        .success()
        .stdout("all checks passed\n");
}

#[test]
fn doctor_fix_dry_run_writes_nothing() {
    let e = env();
    let fresh = e.data.path().join("fresh");
    pkg(&fresh, &["doctor", "--fix", "--dry-run"])
        .assert()
        .failure()
        .code(4)
        .stdout(predicate::str::contains("would create data directory"));
    assert!(!fresh.exists());
}

#[test]
fn doctor_never_overwrites_malformed_data() {
    let e = env();
    std::fs::create_dir_all(e.data.path()).unwrap();
    std::fs::write(e.data.path().join("installed.json"), "{broken").unwrap();
    pkg(e.data.path(), &["doctor"])
        .assert()
        .failure()
        .code(4)
        .stdout(predicate::str::contains(
            "problem: installed.json is malformed",
        ));
    pkg(e.data.path(), &["doctor", "--fix"])
        .assert()
        .failure()
        .code(4);
    assert_eq!(
        std::fs::read_to_string(e.data.path().join("installed.json")).unwrap(),
        "{broken"
    );
}

#[test]
fn doctor_flags_orphaned_packages_and_missing_repos() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["install", "base", "--version", "1.0.0"])
        .assert()
        .success();
    pkg(e.data.path(), &["repo", "remove", "main"])
        .assert()
        .success();
    pkg(e.data.path(), &["doctor"])
        .assert()
        .failure()
        .code(4)
        .stdout(predicate::str::contains(
            "installed package 'base' is orphaned",
        ));
}

#[test]
fn doctor_flags_invalid_config_keys() {
    let e = env();
    std::fs::create_dir_all(e.data.path()).unwrap();
    std::fs::write(e.data.path().join("config.json"), r#"{ "Bad": "x" }"#).unwrap();
    pkg(e.data.path(), &["doctor"])
        .assert()
        .failure()
        .code(4)
        .stdout(predicate::str::contains("invalid configuration key 'Bad'"));
}

#[test]
fn doctor_json_output() {
    let e = env();
    let output = pkg(e.data.path(), &["--json", "doctor"])
        .assert()
        .failure()
        .code(4)
        .get_output()
        .clone();
    let out: Value = serde_json::from_slice(&output.stdout).unwrap();
    assert_eq!(out["ok"], json!(false));
    assert!(out["problems"].as_array().unwrap().len() >= 3);
    pkg(e.data.path(), &["doctor", "--fix"]).assert().success();
    let out = ok_json(e.data.path(), &["--json", "doctor"]);
    assert_eq!(out["ok"], json!(true));
}

// ----------------------------------------------------- CLI behavior rules

#[test]
fn help_and_version_exit_zero() {
    let e = env();
    pkg(e.data.path(), &["--help"])
        .assert()
        .success()
        .stdout(predicate::str::contains("install"));
    pkg(e.data.path(), &["--version"])
        .assert()
        .success()
        .stdout(predicate::str::contains("pkg"));
}

#[test]
fn mistyped_subcommand_suggests_and_exits_two() {
    let e = env();
    pkg(e.data.path(), &["serch", "base"])
        .assert()
        .failure()
        .code(2)
        .stderr(predicate::str::contains("unrecognized subcommand 'serch'"))
        .stderr(predicate::str::contains("'search'"));
}

#[test]
fn subcommand_abbreviations_are_not_accepted() {
    let e = env();
    e.register("main");
    // 'inst' must NOT be resolved to 'install'.
    pkg(e.data.path(), &["inst", "base"])
        .assert()
        .failure()
        .code(2)
        .stderr(predicate::str::contains("unrecognized subcommand 'inst'"));
    pkg(e.data.path(), &["repo", "ad", "main", &e.repo_str()])
        .assert()
        .failure()
        .code(2);
}

#[test]
fn flag_abbreviations_are_not_accepted() {
    let e = env();
    pkg(e.data.path(), &["--verb", "search", "x"])
        .assert()
        .failure()
        .code(2);
    pkg(e.data.path(), &["search", "--jsonx", "x"])
        .assert()
        .failure()
        .code(2)
        .stderr(predicate::str::contains("--jsonx"));
}

#[test]
fn aliases_work() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["find", "liba"]).assert().success();
    pkg(e.data.path(), &["repo", "ls"]).assert().success();
    pkg(e.data.path(), &["ls"]).assert().failure().code(2);
    pkg(e.data.path(), &["i", "extra"])
        .assert()
        .success()
        .stdout("install extra 1.0.0 (from main)\n");
    pkg(e.data.path(), &["add", "base", "--version", "1.0.0"])
        .assert()
        .success();
    pkg(e.data.path(), &["rm", "base"]).assert().success();
    pkg(e.data.path(), &["show", "extra"]).assert().success();
    pkg(e.data.path(), &["up", "extra"]).assert().success();
    pkg(e.data.path(), &["health"]).assert().failure().code(4); // nothing exists yet
}

#[test]
fn json_errors_go_to_stdout_stderr_stays_clean() {
    let e = env();
    e.register("main");
    let output = pkg(e.data.path(), &["--json", "install", "nope"])
        .assert()
        .failure()
        .code(3);
    let value: Value = serde_json::from_slice(&output.get_output().stdout).unwrap();
    assert_eq!(value["error"]["kind"], "not_found");
    assert_eq!(value["error"]["exit_code"], 3);
    assert_eq!(output.get_output().stderr, Vec::<u8>::new());
}

#[test]
fn verbose_diagnostics_go_to_stderr_only() {
    let e = env();
    e.register("main");
    let output = pkg(e.data.path(), &["--verbose", "search", "lib"])
        .assert()
        .success()
        .stdout("liba 1.0.0 - Library A (repos: main)\nlibb 1.0.0 - Library B (repos: main)\n");
    assert!(output
        .get_output()
        .stderr
        .windows(9)
        .any(|w| w == b"[verbose]"));
}

#[test]
fn data_dir_env_var_override() {
    let e = env();
    let via_env = tempdir().unwrap();
    let explicit = tempdir().unwrap();
    pkg_env(
        "PKG_DATA_DIR",
        via_env.path(),
        &["config", "set", "color", "auto"],
    )
    .assert()
    .success();
    assert!(via_env.path().join("config.json").exists());
    assert!(!e.data.path().join("config.json").exists());
    // --data-dir beats the environment variable: the empty explicit dir has
    // no such key.
    let mut cmd = Command::cargo_bin("pkg").unwrap();
    cmd.env("PKG_DATA_DIR", via_env.path())
        .arg("--data-dir")
        .arg(explicit.path())
        .args(["config", "get", "color"]);
    cmd.assert().failure().code(3);
    assert!(!explicit.path().join("config.json").exists());
}

#[test]
fn data_dir_path_with_spaces() {
    let e = env(); // must stay alive: it owns the fixture repository
    let base = tempdir().unwrap();
    let data = base.path().join("data dir with spaces");
    pkg(&data, &["repo", "add", "main", &e.repo_str()])
        .assert()
        .success();
    pkg(&data, &["install", "extra"]).assert().success();
    assert!(data.join("installed.json").exists());
}

#[test]
fn global_flags_work_after_subcommand() {
    let e = env();
    e.register("main");
    // Global flags are accepted both before and after the subcommand.
    pkg(e.data.path(), &["install", "extra", "--dry-run", "--json"])
        .assert()
        .success();
    assert!(!e.data.path().join("installed.json").exists());
}

// ------------------------------------------------ malformed repository data

#[test]
fn malformed_repository_index_is_failure() {
    let e = env();
    e.register("main");
    std::fs::write(e.repo.path().join("index.json"), "{nope").unwrap();
    pkg(e.data.path(), &["search", "base"])
        .assert()
        .failure()
        .code(4)
        .stderr(predicate::str::contains("malformed index.json"));
}

#[test]
fn missing_repository_index_is_failure() {
    let e = env();
    std::fs::remove_file(e.repo.path().join("index.json")).unwrap();
    e.register("main");
    pkg(e.data.path(), &["search", "base"])
        .assert()
        .failure()
        .code(4)
        .stderr(predicate::str::contains("cannot read"));
}

#[test]
fn invalid_manifest_in_repository_is_failure() {
    let e = env();
    write_repo(
        e.repo.path(),
        vec![json!({
            "name": "okay",
            "version": "1.0.0",
            "dependencies": {"dep": "not a version!!"},
        })],
    );
    e.register("main");
    pkg(e.data.path(), &["install", "okay"])
        .assert()
        .failure()
        .code(4)
        .stderr(predicate::str::contains("invalid version constraint"));
}

#[test]
fn malformed_installed_file_blocks_operations() {
    let e = env();
    e.register("main");
    std::fs::create_dir_all(e.data.path()).unwrap();
    std::fs::write(e.data.path().join("installed.json"), "{oops").unwrap();
    pkg(e.data.path(), &["install", "base"])
        .assert()
        .failure()
        .code(4)
        .stderr(predicate::str::contains("malformed file"));
    pkg(e.data.path(), &["remove", "base"])
        .assert()
        .failure()
        .code(4);
}

// ------------------------------------------------------------- unit extras

#[test]
fn exit_codes_are_documented_values() {
    use pkg::error::PkgError;
    assert_eq!(PkgError::usage("x").exit_code(), 2);
    assert_eq!(PkgError::not_found("x").exit_code(), 3);
    assert_eq!(PkgError::failure("x").exit_code(), 4);
}

#[test]
fn path_helpers_cover_unicode_names() {
    // Names like 'café-ui' are always safe path components.
    assert!(pkg::model::validate_name("package", "café-ui").is_ok());
    assert!(pkg::model::validate_name("repository", "Café_2").is_ok());
    assert!(pkg::model::validate_name("package", "a/b").is_err());
}

#[test]
fn repo_index_schema_accepts_optional_dependencies_alias() {
    let e = env();
    write_repo(
        e.repo.path(),
        vec![json!({
            "name": "aliased",
            "version": "1.0.0",
            "optional_dependencies": {"extra": "^1.0.0"},
        })],
    );
    e.register("main");
    pkg(e.data.path(), &["info", "aliased"])
        .assert()
        .success()
        .stdout(predicate::str::contains(
            "optional dependencies: extra ^1.0.0",
        ));
}

#[test]
fn repeated_boolean_flag_is_a_clear_usage_error() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["--verbose", "--verbose", "search", "liba"])
        .assert()
        .failure()
        .code(2)
        .stderr(predicate::str::contains(
            "the argument '--verbose' cannot be used multiple times",
        ));
}

#[test]
fn write_atomic_leaves_no_temp_files_in_real_use() {
    let e = env();
    e.register("main");
    pkg(e.data.path(), &["install", "base"]).assert().success();
    let entries: Vec<PathBuf> = std::fs::read_dir(e.data.path())
        .unwrap()
        .map(|e| e.unwrap().path())
        .filter(|p| {
            p.file_name()
                .map(|n| n.to_string_lossy().ends_with(".tmp"))
                .unwrap_or(false)
        })
        .collect();
    assert!(entries.is_empty(), "temp files left behind: {entries:?}");
}
