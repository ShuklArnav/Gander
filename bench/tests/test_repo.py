"""Tests for `pkg repo add|remove|list`."""

from __future__ import annotations

import json

from conftest import write_repo


def test_repo_add_and_list(run, repos, data_dir):
    result = run("repo", "add", str(repos["main"]), "--name", "main")
    assert result.exit_code == 0, result.output
    assert "Added repository 'main'" in result.stdout

    registry = json.loads((data_dir / "repos.json").read_text(encoding="utf-8"))
    assert registry == {"repos": [{"name": "main", "path": str(repos["main"])}]}

    result = run("repo", "list")
    assert result.exit_code == 0
    assert f"main: {repos['main']}" in result.stdout


def test_repo_add_multiple_paths(run, tmp_path, data_dir):
    one = write_repo(
        tmp_path / "one",
        [{"name": "a", "version": "1.0.0", "description": "", "dependencies": []}],
    )
    two = write_repo(
        tmp_path / "two",
        [{"name": "b", "version": "1.0.0", "description": "", "dependencies": []}],
    )
    result = run("repo", "add", str(one), str(two))
    assert result.exit_code == 0, result.output
    result = run("repo", "list")
    assert "one:" in result.stdout and "two:" in result.stdout


def test_repo_add_nonexistent_path(run, tmp_path):
    result = run("repo", "add", str(tmp_path / "nope"))
    assert result.exit_code == 2  # click argument type validation
    assert "does not exist" in result.stderr


def test_repo_add_missing_metadata(run, tmp_path):
    empty = tmp_path / "empty"
    empty.mkdir()
    result = run("repo", "add", str(empty), "--name", "empty")
    assert result.exit_code == 20
    assert "no metadata.json" in result.stderr


def test_repo_add_malformed_metadata(run, tmp_path):
    bad = tmp_path / "bad"
    bad.mkdir()
    (bad / "metadata.json").write_text("{not json", encoding="utf-8")
    result = run("repo", "add", str(bad), "--name", "bad")
    assert result.exit_code == 20
    assert "malformed" in result.stderr


def test_repo_add_metadata_invalid_version(run, tmp_path):
    bad = write_repo(
        tmp_path / "badver",
        [{"name": "a", "version": "banana", "description": "", "dependencies": []}],
    )
    result = run("repo", "add", str(bad), "--name", "badver")
    assert result.exit_code == 20
    assert "Invalid version" in result.stderr


def test_repo_add_metadata_invalid_name(run, tmp_path):
    bad = write_repo(
        tmp_path / "badname",
        [
            {
                "name": "bad name!",
                "version": "1.0.0",
                "description": "",
                "dependencies": [],
            }
        ],
    )
    result = run("repo", "add", str(bad), "--name", "badname")
    assert result.exit_code == 20
    assert "package name" in result.stderr
    assert "must start with a letter" in result.stderr


def test_repo_add_metadata_wrong_shape(run, tmp_path):
    bad = tmp_path / "shape"
    bad.mkdir()
    (bad / "metadata.json").write_text(json.dumps({"stuff": []}), encoding="utf-8")
    result = run("repo", "add", str(bad), "--name", "shape")
    assert result.exit_code == 20
    assert "'packages' list" in result.stderr


def test_repo_add_duplicate_name(run, repos):
    run("repo", "add", str(repos["main"]), "--name", "main")
    result = run("repo", "add", str(repos["extra"]), "--name", "main")
    assert result.exit_code == 20
    assert "already registered" in result.stderr


def test_repo_add_duplicate_path(run, repos):
    run("repo", "add", str(repos["main"]), "--name", "main")
    result = run("repo", "add", str(repos["main"]), "--name", "other")
    assert result.exit_code == 20
    assert "already registered" in result.stderr


def test_repo_add_space_in_name_requires_explicit_name(run, tmp_path):
    spaced = write_repo(
        tmp_path / "spaced dir",
        [{"name": "a", "version": "1.0.0", "description": "", "dependencies": []}],
    )
    result = run("repo", "add", str(spaced))
    assert result.exit_code == 20
    assert "--name" in result.stderr
    # with an explicit name it works
    result = run("repo", "add", str(spaced), "--name", "spaced")
    assert result.exit_code == 0


def test_repo_add_name_with_multiple_paths_is_usage_error(run, tmp_path):
    a = write_repo(
        tmp_path / "a",
        [{"name": "a", "version": "1.0.0", "description": "", "dependencies": []}],
    )
    b = write_repo(
        tmp_path / "b",
        [{"name": "b", "version": "1.0.0", "description": "", "dependencies": []}],
    )
    result = run("repo", "add", str(a), str(b), "--name", "x")
    assert result.exit_code == 2


def test_repo_remove_and_alias(run, repos, main_added):
    result = run("repo", "rm", "main")  # alias
    assert result.exit_code == 0, result.output
    assert "Removed repository 'main'" in result.stdout
    assert run("repo", "list").stdout.strip() == "no repositories registered"


def test_repo_remove_unknown(run):
    result = run("repo", "remove", "ghost")
    assert result.exit_code == 10
    assert "not registered" in result.stderr


def test_repo_list_sorted_and_json(run, both_added):
    result = run("repo", "ls", "--json")
    assert result.exit_code == 0
    data = json.loads(result.stdout)
    assert [r["name"] for r in data["repos"]] == ["extra", "main"]


def test_repo_abbreviation_rejected(run, repos):
    result = run("repo", "ad", str(repos["main"]))
    assert result.exit_code == 2  # 'ad' must not be treated as 'add'
    assert "add" in result.stderr  # but a suggestion is offered


def test_repo_remove_multiple(run, both_added):
    result = run("repo", "remove", "main", "extra")
    assert result.exit_code == 0
    assert json.loads(run("repo", "list", "--json").stdout)["repos"] == []