"""CLI behavior: usage errors, suggestions, aliases, JSON/verbose/dry-run."""

from __future__ import annotations

import json

from pkg.cli import cli


def test_no_arguments_shows_help(run):
    # click 8.2+ convention: a bare group prints its help to stderr and exits 2
    result = run()
    assert result.exit_code == 2
    assert "Usage:" in result.stderr
    assert result.stdout == ""


def test_help_and_version(run):
    assert run("--help").exit_code == 0
    assert run("install", "--help").exit_code == 0
    result = run("--version")
    assert result.exit_code == 0
    assert "0.1.0" in result.stdout


def test_unknown_command_gets_suggestion(run):
    result = run("instal", "alpha")
    assert result.exit_code == 2
    assert "No such command" in result.stderr
    assert "install" in result.stderr


def test_command_abbreviations_are_not_guessed(run, main_added, data_dir):
    result = run("ins", "alpha")
    assert result.exit_code == 2
    assert "No such command" in result.stderr
    # the abbreviation was rejected, so nothing was installed
    assert not (data_dir / "installed.json").exists()


def test_unknown_option_gets_suggestion(run, main_added):
    result = run("install", "alpha", "--dry-runn")
    assert result.exit_code == 2
    assert "No such option" in result.stderr
    assert "Did you mean: --dry-run?" in result.stderr


def test_unknown_option_suggests_json(run, main_added):
    result = run("search", "alpha", "--jsn")
    assert result.exit_code == 2
    assert "--json" in result.stderr


def test_unknown_subcommand_suggestion(run, repos):
    result = run("repo", "lst")
    assert result.exit_code == 2
    assert "list" in result.stderr


def test_missing_required_arguments_is_usage_error(run):
    assert run("install").exit_code == 2
    assert run("info").exit_code == 2
    assert run("search").exit_code == 2
    assert run("config", "get").exit_code == 2


def test_global_flags_before_and_after_subcommand(run, main_added):
    before = run("--json", "search", "alpha")
    after = run("search", "alpha", "--json")
    assert before.exit_code == 0 and after.exit_code == 0
    assert json.loads(before.stdout) == json.loads(after.stdout)


def test_dry_run_accepted_on_read_only_commands(run, main_added):
    result = run("search", "alpha", "--dry-run")
    assert result.exit_code == 0
    result = run("info", "alpha", "--dry-run")
    assert result.exit_code == 0


def test_json_error_object_on_stdout(run, main_added):
    result = run("install", "ghost", "--json")
    assert result.exit_code == 10
    payload = json.loads(result.stdout)
    assert payload["error"]["code"] == 10
    assert "was not found" in payload["error"]["message"]


def test_json_mode_human_output_stays_off_stdout(run, main_added):
    result = run("--json", "repo", "list")
    assert result.exit_code == 0
    json.loads(result.stdout)  # pure JSON, nothing else on stdout
    assert "no repositories" not in result.stdout


def test_verbose_diagnostics_go_to_stderr(run, main_added):
    result = run("--verbose", "repo", "list")
    assert result.exit_code == 0
    assert "data directory" in result.stderr
    assert "data directory" not in result.stdout


def test_exit_code_mapping_for_usage_vs_app_errors(run, main_added):
    assert run("definitely-not-a-command").exit_code == 2  # usage
    assert run("install", "ghost").exit_code == 10  # not found
    assert run("install", "gamma").exit_code == 12  # missing dependency
    assert run("install", "conflicted").exit_code == 11  # conflict


def test_data_dir_flag_overrides_env(run, runner, data_dir, tmp_path, repos):
    other = tmp_path / "other data"
    result = runner.invoke(
        cli,
        ["--data-dir", str(other), "repo", "add", str(repos["main"]), "--name", "main"],
        env={"PKG_DATA_DIR": str(data_dir)},
    )
    assert result.exit_code == 0, result.output
    assert (other / "repos.json").exists()
    assert not (data_dir / "repos.json").exists()


def test_spaces_in_paths_end_to_end(run, tmp_path, data_dir):
    """Data dir and repo dir both contain spaces; everything still works."""
    repo = tmp_path / "repo with spaces"
    repo.mkdir()
    (repo / "metadata.json").write_text(
        json.dumps(
            {
                "packages": [
                    {
                        "name": "zeta",
                        "version": "1.0.0",
                        "description": "",
                        "dependencies": [],
                    }
                ]
            }
        ),
        encoding="utf-8",
    )
    assert run("repo", "add", str(repo), "--name", "spaced").exit_code == 0
    assert run("install", "zeta").exit_code == 0
    installed = json.loads((data_dir / "installed.json").read_text(encoding="utf-8"))
    assert installed["zeta"]["version"] == "1.0.0"