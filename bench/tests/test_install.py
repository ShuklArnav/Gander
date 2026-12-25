"""Tests for `pkg install`: resolution, dry-run, versions, edge cases."""

from __future__ import annotations

import json

from conftest import read_installed


def test_install_simple(run, main_added, installed_state):
    result = run("install", "alpha")
    assert result.exit_code == 0, result.output
    assert "Installed alpha 1.0.0" in result.stdout

    state = read_installed(installed_state)
    assert state["alpha"]["version"] == "1.0.0"
    assert state["alpha"]["repo"] == "main"
    assert state["alpha"]["dependencies"] == []


def test_install_pulls_required_dependencies(run, main_added, installed_state):
    result = run("install", "beta")
    assert result.exit_code == 0, result.output
    state = read_installed(installed_state)
    assert state["beta"]["dependencies"] == ["alpha"]
    assert state["alpha"]["version"] == "1.0.0"


def test_install_plan_is_sorted_deterministically(run, main_added):
    result = run("install", "beta", "--json")
    assert result.exit_code == 0
    plan = json.loads(result.stdout)["plan"]
    assert [e["name"] for e in plan] == ["alpha", "beta"]


def test_install_multiple_names(run, main_added, installed_state):
    result = run("install", "alpha", "beta")
    assert result.exit_code == 0, result.output
    state = read_installed(installed_state)
    assert set(state) == {"alpha", "beta"}


def test_install_unknown_package_exit_code(run, main_added):
    result = run("install", "ghost")
    assert result.exit_code == 10
    assert "was not found in any repository" in result.stderr


def test_install_unknown_package_json_error(run, main_added):
    result = run("--json", "install", "ghost")
    assert result.exit_code == 10
    payload = json.loads(result.stdout)
    assert payload["error"]["code"] == 10
    assert payload["error"]["type"] == "package_not_found"


def test_install_invalid_package_name(run, main_added):
    result = run("install", "bad name!")
    assert result.exit_code == 20
    assert "invalid package name" in result.stderr


def test_install_specific_version(run, both_added, installed_state):
    result = run("install", "alpha", "--version", "1.0.0")
    assert result.exit_code == 0, result.output
    assert read_installed(installed_state)["alpha"]["version"] == "1.0.0"


def test_install_picks_newest_across_repos(run, both_added, installed_state):
    result = run("install", "alpha")
    assert result.exit_code == 0, result.output
    assert read_installed(installed_state)["alpha"]["version"] == "2.0.0"
    assert read_installed(installed_state)["alpha"]["repo"] == "extra"


def test_install_requested_version_missing(run, both_added):
    result = run("install", "alpha", "--version", "9.9.9")
    assert result.exit_code == 11
    assert "version conflict" in result.stderr


def test_install_invalid_version_string(run, main_added):
    result = run("install", "alpha", "--version", "not.a.version")
    assert result.exit_code == 20
    assert "invalid version" in result.stderr


def test_install_version_with_multiple_names_is_usage_error(run, main_added):
    result = run("install", "alpha", "beta", "--version", "1.0.0")
    assert result.exit_code == 2


def test_install_missing_dependency(run, main_added):
    result = run("install", "gamma")
    assert result.exit_code == 12
    assert "dependency 'ghost'" in result.stderr
    assert "required by" in result.stderr


def test_install_circular_dependency(run, main_added):
    result = run("install", "cyc-a")
    assert result.exit_code == 11
    assert "dependency cycle detected: cyc-a -> cyc-b -> cyc-a" in result.stderr


def test_install_conflicting_constraints(run, main_added):
    result = run("install", "conflicted")
    assert result.exit_code == 11
    assert "version conflict for 'alpha'" in result.stderr


def test_install_dry_run_changes_nothing(run, main_added, installed_state, data_dir):
    before = sorted(p.name for p in data_dir.iterdir())
    result = run("install", "beta", "--dry-run")
    assert result.exit_code == 0, result.output
    assert "Would install alpha 1.0.0" in result.stdout
    assert "Would install beta 1.0.0" in result.stdout
    after = sorted(p.name for p in data_dir.iterdir())
    assert after == before
    assert not installed_state.exists()


def test_install_dry_run_leaves_existing_state_untouched(
    run, main_added, installed_state
):
    run("install", "alpha")
    before = installed_state.read_bytes()
    result = run("install", "beta", "--dry-run")
    assert result.exit_code == 0, result.output
    assert installed_state.read_bytes() == before
    # the real install does change state
    run("install", "beta")
    assert "beta" in read_installed(installed_state)


def test_install_already_installed_is_a_no_op(run, main_added, installed_state):
    run("install", "alpha")
    before = installed_state.read_bytes()
    result = run("install", "alpha")
    assert result.exit_code == 0, result.output
    assert "already installed" in result.stdout
    assert "nothing to do" in result.stdout
    assert installed_state.read_bytes() == before


def test_install_optional_dependencies_reported_not_installed(
    run, main_added, installed_state
):
    result = run("install", "delta")
    assert result.exit_code == 0, result.output
    assert "optional dependency not installed: omega >=1.0.0" in result.stdout
    state = read_installed(installed_state)
    assert set(state) == {"alpha", "delta"}  # omega must not be pulled in


def test_install_unicode_package(run, main_added, installed_state):
    result = run("install", "café")
    assert result.exit_code == 0, result.output
    assert "Installed café 3.2.1" in result.stdout
    assert read_installed(installed_state)["café"]["version"] == "3.2.1"


def test_install_upgrade_via_explicit_version(run, both_added, installed_state):
    run("install", "alpha", "--version", "1.0.0")
    result = run("install", "alpha", "--version", "2.0.0")
    assert result.exit_code == 0, result.output
    assert "Upgraded alpha 2.0.0 (was 1.0.0)" in result.stdout


def test_install_downgrade_via_explicit_version(run, both_added, installed_state):
    run("install", "alpha")  # newest: 2.0.0
    result = run("install", "alpha", "--version", "1.0.0")
    assert result.exit_code == 0, result.output
    assert "Downgraded alpha 1.0.0 (was 2.0.0)" in result.stdout
    assert read_installed(installed_state)["alpha"]["version"] == "1.0.0"


def test_install_json_stdout_is_pure_json_even_with_verbose(run, main_added):
    result = run("--json", "--verbose", "install", "beta")
    assert result.exit_code == 0, result.output
    payload = json.loads(result.stdout)  # must parse: no human text on stdout
    assert payload["changed"] == 2
    assert {e["action"] for e in payload["plan"]} == {"install"}
    assert "data directory" in result.stderr  # verbose diagnostics went to stderr


def test_install_malformed_installed_state_is_rejected(
    run, main_added, installed_state
):
    installed_state.parent.mkdir(parents=True, exist_ok=True)
    installed_state.write_text("{oops", encoding="utf-8")
    result = run("install", "alpha")
    assert result.exit_code == 20
    assert "malformed installed state" in result.stderr