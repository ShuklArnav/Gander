"""Tests for `pkg config` and `pkg doctor`, including malformed data files."""

from __future__ import annotations

import json

from conftest import read_installed, write_installed


# ---------------------------------------------------------------------------
# config
# ---------------------------------------------------------------------------
def test_config_get_defaults(run, main_added):
    result = run("config", "get", "auto_cascade")
    assert result.exit_code == 0, result.output
    assert "auto_cascade = false" in result.stdout
    result = run("config", "get", "default_repo")
    assert "default_repo = not set" in result.stdout


def test_config_set_and_unset_bool(run, main_added, data_dir):
    result = run("config", "set", "auto_cascade", "true")
    assert result.exit_code == 0, result.output
    assert "Set auto_cascade = true" in result.stdout
    stored = json.loads((data_dir / "config.json").read_text(encoding="utf-8"))
    assert stored == {"auto_cascade": True}
    assert "auto_cascade = true" in run("config", "get", "auto_cascade").stdout
    result = run("config", "unset", "auto_cascade")
    assert result.exit_code == 0, result.output
    assert "auto_cascade = false" in run("config", "get", "auto_cascade").stdout


def test_config_unset_when_already_unset(run, main_added):
    result = run("config", "unset", "auto_cascade")
    assert result.exit_code == 0, result.output
    assert "was already unset" in result.stdout


def test_config_set_invalid_bool(run, main_added):
    result = run("config", "set", "auto_cascade", "maybe")
    assert result.exit_code == 13
    assert "invalid value" in result.stderr


def test_config_unknown_key(run, main_added):
    for args in (("get", "bogus"), ("set", "bogus", "1"), ("unset", "bogus")):
        result = run("config", *args)
        assert result.exit_code == 13
        assert "unknown configuration key" in result.stderr


def test_config_default_repo_must_be_registered(run, both_added):
    result = run("config", "set", "default_repo", "nope")
    assert result.exit_code == 13
    assert "not registered" in result.stderr
    result = run("config", "set", "default_repo", "main")
    assert result.exit_code == 0, result.output


def test_config_json_roundtrip(run, main_added):
    result = run("--json", "config", "set", "auto_cascade", "yes")
    payload = json.loads(result.stdout)
    assert payload == {"key": "auto_cascade", "value": True}
    payload = json.loads(run("--json", "config", "get", "auto_cascade").stdout)
    assert payload == {"key": "auto_cascade", "value": True}


def test_config_file_malformed(run, main_added, data_dir):
    data_dir.mkdir(parents=True, exist_ok=True)
    (data_dir / "config.json").write_text("{broken", encoding="utf-8")
    result = run("config", "get", "auto_cascade")
    assert result.exit_code == 13
    assert "malformed config file" in result.stderr
    # it also blocks state-changing commands with a clear diagnostic
    result = run("install", "alpha")
    assert result.exit_code == 13


def test_config_file_empty_uses_defaults(run, main_added, data_dir):
    data_dir.mkdir(parents=True, exist_ok=True)
    (data_dir / "config.json").write_text("", encoding="utf-8")
    result = run("config", "get", "auto_cascade")
    assert result.exit_code == 0, result.output
    assert "auto_cascade = false" in result.stdout


def test_config_file_partially_populated(run, main_added, data_dir):
    data_dir.mkdir(parents=True, exist_ok=True)
    (data_dir / "config.json").write_text('{"auto_cascade": true}', encoding="utf-8")
    assert "default_repo = not set" in run("config", "get", "default_repo").stdout


def test_config_file_unknown_key_tolerated_but_reported(run, main_added, data_dir):
    data_dir.mkdir(parents=True, exist_ok=True)
    (data_dir / "config.json").write_text(
        '{"bogus": 1, "auto_cascade": true}', encoding="utf-8"
    )
    assert "auto_cascade = true" in run("config", "get", "auto_cascade").stdout
    result = run("doctor")
    assert result.exit_code == 20
    assert "unknown configuration key 'bogus'" in result.stdout


def test_config_file_wrong_value_type(run, main_added, data_dir):
    data_dir.mkdir(parents=True, exist_ok=True)
    (data_dir / "config.json").write_text(
        '{"auto_cascade": "please"}', encoding="utf-8"
    )
    result = run("config", "get", "auto_cascade")
    assert result.exit_code == 13
    result = run("doctor")
    assert "must be of type bool" in result.stdout


def test_config_set_preserves_unknown_keys(run, main_added, data_dir):
    data_dir.mkdir(parents=True, exist_ok=True)
    (data_dir / "config.json").write_text('{"future_key": 42}', encoding="utf-8")
    run("config", "set", "auto_cascade", "true")
    stored = json.loads((data_dir / "config.json").read_text(encoding="utf-8"))
    assert stored == {"future_key": 42, "auto_cascade": True}


# ---------------------------------------------------------------------------
# doctor
# ---------------------------------------------------------------------------
def test_doctor_healthy(run, both_added):
    run("install", "alpha")
    result = run("doctor")
    assert result.exit_code == 0, result.output
    assert "no problems detected" in result.stdout
    data = json.loads(run("--json", "doctor").stdout)
    assert data == {"healthy": True, "issues": []}


def test_doctor_missing_data_dir(run, data_dir):
    result = run("doctor")
    assert result.exit_code == 20
    assert "data directory" in result.stdout
    assert not data_dir.exists()  # plain doctor does not create anything
    result = run("doctor", "--fix")
    assert result.exit_code == 0, result.output
    assert data_dir.is_dir()
    assert "all detected problems were fixed" in result.stdout


def test_doctor_dead_repo_path_and_fix(run, repos, both_added):
    import shutil

    shutil.rmtree(repos["extra"])
    result = run("doctor")
    assert result.exit_code == 20
    assert "does not exist" in result.stdout
    result = run("doctor", "--fix")
    assert result.exit_code == 0, result.output
    names = [
        r["name"] for r in json.loads(run("repo", "list", "--json").stdout)["repos"]
    ]
    assert names == ["main"]


def test_doctor_broken_repo_metadata_and_fix(run, repos, both_added):
    (repos["extra"] / "metadata.json").write_text("nope", encoding="utf-8")
    result = run("doctor")
    assert result.exit_code == 20
    assert "malformed" in result.stdout
    result = run("doctor", "--fix")
    assert result.exit_code == 0, result.output
    names = [
        r["name"] for r in json.loads(run("repo", "list", "--json").stdout)["repos"]
    ]
    assert names == ["main"]


def test_doctor_malformed_config_fix_resets_file(run, main_added, data_dir):
    data_dir.mkdir(parents=True, exist_ok=True)
    (data_dir / "config.json").write_text("{nope", encoding="utf-8")
    assert run("doctor").exit_code == 20
    result = run("doctor", "--fix")
    assert result.exit_code == 0, result.output
    assert json.loads((data_dir / "config.json").read_text(encoding="utf-8")) == {}
    assert run("config", "get", "auto_cascade").exit_code == 0


def test_doctor_malformed_installed_state_never_fixed(
    run, main_added, data_dir, installed_state
):
    run("install", "alpha")
    installed_state.write_text("{corrupt", encoding="utf-8")
    before = installed_state.read_bytes()
    result = run("doctor", "--fix")
    assert result.exit_code == 20  # issue remains
    assert "not auto-fixed" in result.stdout
    assert installed_state.read_bytes() == before  # user data untouched


def test_doctor_orphaned_install_not_silently_deleted(run, main_added, installed_state):
    run("install", "alpha")
    run("repo", "remove", "main")
    before = installed_state.read_bytes()
    result = run("doctor")
    assert result.exit_code == 20
    assert "does not exist in any repository" in result.stdout
    result = run("doctor", "--fix")
    assert result.exit_code == 20
    assert installed_state.read_bytes() == before


def test_doctor_reports_missing_installed_dependency(run, main_added, installed_state):
    run("install", "alpha")
    state = read_installed(installed_state)
    state["alpha"]["dependencies"] = ["ghost"]
    write_installed(installed_state, state)
    result = run("doctor")
    assert result.exit_code == 20
    assert "depends on 'ghost' which is not installed" in result.stdout


def test_doctor_malformed_repos_registry(run, data_dir):
    data_dir.mkdir(parents=True, exist_ok=True)
    (data_dir / "repos.json").write_text(
        "[]", encoding="utf-8"
    )  # wrong shape: list not object
    result = run("doctor")
    assert result.exit_code == 20
    assert "repository registry" in result.stdout
    assert run("doctor", "--fix").exit_code == 20  # never auto-deletes registrations


def test_doctor_fix_never_touches_installed_state_when_healthy(
    run, main_added, installed_state
):
    run("install", "beta")
    before = installed_state.read_bytes()
    result = run("doctor", "--fix")
    assert result.exit_code == 0, result.output
    assert installed_state.read_bytes() == before