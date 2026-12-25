"""Tests for `pkg remove` (cascade, dependents) and `pkg update`."""

from __future__ import annotations

import json

from conftest import read_installed, write_repo


def test_remove_not_installed(run, main_added):
    result = run("remove", "ghost")
    assert result.exit_code == 10
    assert "is not installed" in result.stderr


def test_remove_without_cascade_blocked_by_dependents(run, main_added, installed_state):
    run("install", "beta")
    result = run("remove", "alpha")
    assert result.exit_code == 11
    assert "cannot remove 'alpha'" in result.stderr
    assert "beta" in result.stderr
    assert "--cascade" in result.stderr  # hint
    state = read_installed(installed_state)
    assert set(state) == {"alpha", "beta"}  # nothing was removed


def test_remove_with_cascade_removes_dependents(run, main_added, installed_state):
    run("install", "beta")
    result = run("remove", "alpha", "--cascade")
    assert result.exit_code == 0, result.output
    state = read_installed(installed_state)
    assert state == {}


def test_remove_cascade_is_transitive(run, tmp_path, data_dir):
    chain = write_repo(
        tmp_path / "chain",
        [
            {"name": "leaf", "version": "1.0.0", "description": "", "dependencies": []},
            {
                "name": "mid",
                "version": "1.0.0",
                "description": "",
                "dependencies": [{"name": "leaf", "specifier": ">=1.0.0"}],
            },
            {
                "name": "top",
                "version": "1.0.0",
                "description": "",
                "dependencies": [{"name": "mid", "specifier": ">=1.0.0"}],
            },
        ],
    )
    run("repo", "add", str(chain), "--name", "chain")
    run("install", "top")
    result = run("remove", "leaf", "--cascade")
    assert result.exit_code == 0, result.output
    assert read_installed(data_dir / "installed.json") == {}


def test_remove_multiple_names_together(run, main_added, installed_state):
    run("install", "alpha", "beta")
    result = run("remove", "alpha", "beta")
    assert result.exit_code == 0, result.output
    assert read_installed(installed_state) == {}


def test_remove_dry_run(run, main_added, installed_state):
    run("install", "beta")
    before = installed_state.read_bytes()
    result = run("remove", "alpha", "--cascade", "--dry-run")
    assert result.exit_code == 0, result.output
    assert "Would remove" in result.stdout
    assert installed_state.read_bytes() == before


def test_remove_alias_rm(run, main_added, installed_state):
    run("install", "alpha")
    result = run("rm", "alpha")
    assert result.exit_code == 0, result.output
    assert read_installed(installed_state) == {}


def test_remove_honors_auto_cascade_config(run, main_added, installed_state):
    run("install", "beta")
    assert run("config", "set", "auto_cascade", "true").exit_code == 0
    result = run("remove", "alpha")  # no --cascade flag
    assert result.exit_code == 0, result.output
    assert read_installed(installed_state) == {}


# ---------------------------------------------------------------------------
# update
# ---------------------------------------------------------------------------
def test_update_single_package(run, repos, main_added, installed_state):
    run("install", "alpha")
    assert run("repo", "add", str(repos["extra"]), "--name", "extra").exit_code == 0
    result = run("update", "alpha")
    assert result.exit_code == 0, result.output
    assert "Updated alpha 1.0.0 -> 2.0.0" in result.stdout
    state = read_installed(installed_state)
    assert state["alpha"]["version"] == "2.0.0"
    assert state["alpha"]["repo"] == "extra"


def test_update_upgrades_dependencies_consistently(
    run, repos, main_added, installed_state
):
    run("install", "beta")  # beta 1.0.0 + alpha 1.0.0 from main
    assert run("repo", "add", str(repos["extra"]), "--name", "extra").exit_code == 0
    result = run("update", "beta")
    assert result.exit_code == 0, result.output
    state = read_installed(installed_state)
    assert state["beta"]["version"] == "2.0.0"
    assert state["alpha"]["version"] == "2.0.0"  # pulled up by beta 2.0.0


def test_update_all(run, repos, main_added, installed_state):
    run("install", "alpha", "beta")
    assert run("repo", "add", str(repos["extra"]), "--name", "extra").exit_code == 0
    result = run("update")
    assert result.exit_code == 0, result.output
    data = json.loads(run("--json", "update").stdout)
    assert data == {
        "dry_run": False,
        "updated": [],
        "up_to_date": ["alpha", "beta"],
        "unavailable": [],
    }
    state = read_installed(installed_state)
    assert state["alpha"]["version"] == "2.0.0"
    assert state["beta"]["version"] == "2.0.0"


def test_update_up_to_date(run, main_added, installed_state):
    run("install", "alpha")
    before = installed_state.read_bytes()
    result = run("update", "alpha")
    assert result.exit_code == 0, result.output
    assert "alpha is up to date" in result.stdout
    assert installed_state.read_bytes() == before


def test_update_not_installed(run, main_added):
    result = run("update", "ghost")
    assert result.exit_code == 10
    assert "is not installed" in result.stderr


def test_update_explicit_name_unavailable_in_repos(run, main_added, installed_state):
    run("install", "alpha")
    run("repo", "remove", "main")
    result = run("update", "alpha")
    assert result.exit_code == 10
    assert "not available in any registered repository" in result.stderr


def test_update_all_skips_unavailable_with_warning(run, main_added, installed_state):
    run("install", "alpha")
    run("repo", "remove", "main")
    result = run("update")
    assert result.exit_code == 0, result.output
    assert "not available in any repository" in result.stderr
    assert "alpha" in json.loads(run("--json", "update").stdout)["unavailable"]


def test_update_dry_run(run, repos, main_added, installed_state):
    run("install", "alpha")
    assert run("repo", "add", str(repos["extra"]), "--name", "extra").exit_code == 0
    before = installed_state.read_bytes()
    result = run("update", "alpha", "--dry-run")
    assert result.exit_code == 0, result.output
    assert "Would update alpha 1.0.0 -> 2.0.0" in result.stdout
    assert installed_state.read_bytes() == before


def test_update_nothing_installed(run, main_added):
    result = run("update")
    assert result.exit_code == 0, result.output
    assert "nothing to update" in result.stdout