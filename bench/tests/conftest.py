"""Shared fixtures: isolated data dir (tmp_path), deterministic repo data."""

from __future__ import annotations

import json
from pathlib import Path

import pytest
from click.testing import CliRunner

from pkg.cli import cli

# --------------------------------------------------------------------------
# deterministic fixture data
# --------------------------------------------------------------------------
PACKAGES_MAIN = [
    {
        "name": "alpha",
        "version": "1.0.0",
        "description": "Alpha core",
        "dependencies": [],
    },
    {
        "name": "beta",
        "version": "1.0.0",
        "description": "Needs alpha",
        "dependencies": [{"name": "alpha", "specifier": ">=1.0.0"}],
    },
    {
        "name": "gamma",
        "version": "1.0.0",
        "description": "Depends on a ghost",
        "dependencies": [{"name": "ghost", "specifier": ">=1.0.0"}],
    },
    {
        "name": "cyc-a",
        "version": "1.0.0",
        "description": "Cycle member A",
        "dependencies": [{"name": "cyc-b", "specifier": ">=1.0.0"}],
    },
    {
        "name": "cyc-b",
        "version": "1.0.0",
        "description": "Cycle member B",
        "dependencies": [{"name": "cyc-a", "specifier": ">=1.0.0"}],
    },
    {
        "name": "delta",
        "version": "1.0.0",
        "description": "Has an optional friend",
        "dependencies": [{"name": "alpha", "specifier": ">=1.0.0"}],
        "optional_dependencies": [{"name": "omega", "specifier": ">=1.0.0"}],
    },
    {
        "name": "conflicted",
        "version": "1.0.0",
        "description": "Impossible constraints",
        "dependencies": [{"name": "alpha", "specifier": ">=99.0.0"}],
    },
    {
        "name": "café",
        "version": "3.2.1",
        "description": "Unicode package",
        "dependencies": [],
    },
]

PACKAGES_EXTRA = [
    {
        "name": "alpha",
        "version": "2.0.0",
        "description": "Alpha core",
        "dependencies": [],
    },
    {
        "name": "beta",
        "version": "2.0.0",
        "description": "Needs alpha 2",
        "dependencies": [{"name": "alpha", "specifier": ">=2.0.0"}],
    },
    {
        "name": "omega",
        "version": "1.5.0",
        "description": "Optional friend",
        "dependencies": [],
    },
    {
        "name": "eta",
        "version": "0.9.0",
        "description": "Only in extra",
        "dependencies": [],
    },
]


def write_repo(path: Path, packages: list[dict]) -> Path:
    """Create a repository directory with a validated metadata.json."""
    path.mkdir(parents=True, exist_ok=True)
    (path / "metadata.json").write_text(
        json.dumps({"packages": packages}, indent=2, ensure_ascii=False),
        encoding="utf-8",
    )
    return path


# --------------------------------------------------------------------------
# fixtures
# --------------------------------------------------------------------------
@pytest.fixture
def data_dir(tmp_path) -> Path:
    """Data directory inside tmp_path; note the deliberate space in the name."""
    return tmp_path / "pkg data"


@pytest.fixture
def runner() -> CliRunner:
    return CliRunner()


@pytest.fixture
def run(runner, data_dir):
    """Invoke the CLI against the isolated data directory."""

    def _run(*args, env=None):
        merged = {"PKG_DATA_DIR": str(data_dir)}
        merged.update(env or {})
        return runner.invoke(cli, [str(a) for a in args], env=merged)

    return _run


@pytest.fixture
def repos(tmp_path) -> dict[str, Path]:
    return {
        "main": write_repo(tmp_path / "main repo", PACKAGES_MAIN),
        "extra": write_repo(tmp_path / "extra repo", PACKAGES_EXTRA),
    }


@pytest.fixture
def main_added(run, repos):
    result = run("repo", "add", str(repos["main"]), "--name", "main")
    assert result.exit_code == 0, result.output
    return result


@pytest.fixture
def both_added(run, repos, main_added):
    result = run("repo", "add", str(repos["extra"]), "--name", "extra")
    assert result.exit_code == 0, result.output
    return result


@pytest.fixture
def installed_state(data_dir) -> Path:
    return data_dir / "installed.json"


def read_installed(installed_state) -> dict:
    return json.loads(installed_state.read_text(encoding="utf-8"))


def write_installed(installed_state, data: dict) -> None:
    installed_state.parent.mkdir(parents=True, exist_ok=True)
    installed_state.write_text(json.dumps(data, indent=2), encoding="utf-8")