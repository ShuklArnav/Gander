"""Tests for `pkg search` and `pkg info`."""

from __future__ import annotations

import json


def test_search_by_name_across_repos_sorted(run, both_added):
    result = run("search", "alpha")
    assert result.exit_code == 0, result.output
    lines = [ln for ln in result.stdout.splitlines() if ln.startswith("alpha ")]
    assert [ln.split()[1] for ln in lines] == [
        "1.0.0",
        "2.0.0",
    ]  # version-ascending, deterministic


def test_search_matches_description_case_insensitively(run, main_added):
    result = run("search", "NEEDS")
    assert result.exit_code == 0, result.output
    assert "beta 1.0.0" in result.stdout


def test_search_no_matches_is_success(run, main_added):
    result = run("search", "zzz-nothing")
    assert result.exit_code == 0
    assert "no packages match" in result.stdout


def test_search_json_valid_and_sorted(run, both_added):
    result = run("search", "alpha", "--json")
    payload = json.loads(result.stdout)
    assert payload["query"] == "alpha"
    assert [m["name"] for m in payload["matches"]] == sorted(
        m["name"] for m in payload["matches"]
    )


def test_search_repo_filter(run, both_added):
    result = run("search", "alpha", "--repo", "main")
    assert result.exit_code == 0, result.output
    assert "(main)" in result.stdout
    assert "(extra)" not in result.stdout


def test_search_repo_filter_repeatable(run, both_added):
    result = run("search", "alpha", "--repo", "main", "--repo", "extra")
    assert result.exit_code == 0, result.output
    assert "(main)" in result.stdout and "(extra)" in result.stdout


def test_search_unknown_repo_filter(run, both_added):
    result = run("search", "alpha", "--repo", "bogus")
    assert result.exit_code == 10
    assert "is not registered" in result.stderr


def test_search_respects_default_repo_config(run, both_added):
    assert run("config", "set", "default_repo", "main").exit_code == 0
    # "only" appears solely in extra's description; restricted to main: no match
    result = run("search", "only")
    assert result.exit_code == 0
    assert "no packages match" in result.stdout
    assert run("config", "unset", "default_repo").exit_code == 0
    assert "eta 0.9.0" in run("search", "only").stdout


def test_search_unicode_query(run, main_added):
    result = run("search", "café")
    assert result.exit_code == 0, result.output
    assert "café 3.2.1" in result.stdout


# ---------------------------------------------------------------------------
# info
# ---------------------------------------------------------------------------
def test_info_available_package(run, main_added):
    result = run("info", "alpha")
    assert result.exit_code == 0, result.output
    assert "name: alpha" in result.stdout
    assert "version: 1.0.0" in result.stdout
    assert "installed: no" in result.stdout


def test_info_installed_package(run, main_added):
    run("install", "alpha")
    result = run("info", "alpha")
    assert result.exit_code == 0, result.output
    assert "installed: yes" in result.stdout
    data = json.loads(run("--json", "info", "alpha").stdout)
    assert data["installed"] is True
    assert data["version"] == "1.0.0"


def test_info_shows_latest_available_when_outdated(run, repos, main_added):
    run("install", "alpha")
    assert run("repo", "add", str(repos["extra"]), "--name", "extra").exit_code == 0
    result = run("info", "alpha")
    assert "latest available: 2.0.0" in result.stdout


def test_info_dependencies_and_optional(run, main_added):
    run("install", "alpha")
    result = run("info", "delta")
    assert result.exit_code == 0, result.output
    assert "dependencies: alpha >=1.0.0" in result.stdout
    assert "optional dependencies: omega >=1.0.0 (not installed)" in result.stdout


def test_info_optional_satisfied(run, both_added):
    run("install", "omega")
    run("install", "alpha")
    result = run("info", "delta")
    assert result.exit_code == 0, result.output
    assert "omega >=1.0.0 (satisfied)" in result.stdout


def test_info_unknown_package(run, main_added):
    result = run("info", "ghost")
    assert result.exit_code == 10
    assert "was not found in any repository" in result.stderr


def test_info_invalid_name(run, main_added):
    result = run("info", "bad name!")
    assert result.exit_code == 20


def test_info_unicode(run, main_added):
    result = run("info", "café")
    assert result.exit_code == 0, result.output
    assert "name: café" in result.stdout