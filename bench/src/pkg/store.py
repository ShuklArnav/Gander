"""Filesystem storage: JSON files with atomic writes and strict validation.

Layout beneath the data directory::

    <data_dir>/
        config.json     flat key/value user configuration
        repos.json      registered repositories, in registration order
        installed.json  simulated installed packages

Every read validates structure; malformed data raises InvalidDataError
with the file path and reason instead of being acted upon.
"""

from __future__ import annotations

import json
import os
import tempfile
from pathlib import Path
from typing import cast

from .errors import InvalidDataError, OperationError
from .models import InstalledRecord, Repository, validate_name


class Store:
    def __init__(self, data_dir: Path) -> None:
        self.data_dir = Path(data_dir)

    # ------------------------------------------------------------------ paths
    @property
    def config_path(self) -> Path:
        return self.data_dir / "config.json"

    @property
    def repos_path(self) -> Path:
        return self.data_dir / "repos.json"

    @property
    def installed_path(self) -> Path:
        return self.data_dir / "installed.json"

    def ensure_dir(self) -> None:
        try:
            self.data_dir.mkdir(parents=True, exist_ok=True)
        except OSError as exc:
            raise OperationError(
                f"cannot create data directory {self.data_dir}: {exc}"
            ) from exc

    # ------------------------------------------------------------- raw json io
    def read_json(self, path: Path, what: str) -> object:
        """Parse a JSON file; report path and reason on any failure."""
        try:
            text = path.read_text(encoding="utf-8")
        except FileNotFoundError:
            raise
        except OSError as exc:
            raise InvalidDataError(f"cannot read {what} at {path}: {exc}") from exc
        if not text.strip():
            # empty file == empty object: safe default, not an error
            return {}
        try:
            return json.loads(text)
        except json.JSONDecodeError as exc:
            raise InvalidDataError(f"malformed {what} at {path}: {exc}") from exc

    def write_json_atomic(self, path: Path, data: object, what: str) -> None:
        """Write JSON atomically: temp file in the same directory, then os.replace."""
        self.ensure_dir()
        payload = json.dumps(data, indent=2, sort_keys=True, ensure_ascii=False) + "\n"
        fd, tmp = tempfile.mkstemp(dir=self.data_dir, prefix=".pkg-", suffix=".tmp")
        try:
            with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as fh:
                fh.write(payload)
            os.replace(tmp, path)
        except OSError as exc:
            try:
                os.unlink(tmp)
            except OSError:
                pass
            raise OperationError(f"cannot write {what} to {path}: {exc}") from exc

    # ----------------------------------------------------------------- config
    def load_config(self) -> dict:
        if not self.config_path.exists():
            return {}
        data = self.read_json(self.config_path, "config file")
        if not isinstance(data, dict):
            raise InvalidDataError(
                f"config file at {self.config_path} must contain a JSON object"
            )
        return data

    def save_config(self, config: dict) -> None:
        self.write_json_atomic(self.config_path, config, "config file")

    # ------------------------------------------------------------------- repos
    def load_repos(self) -> list[Repository]:
        if not self.repos_path.exists():
            return []
        data = self.read_json(self.repos_path, "repository registry")
        if not isinstance(data, dict) or not isinstance(data.get("repos"), list):
            raise InvalidDataError(
                f"repository registry at {self.repos_path} must be an object like "
                '{"repos": [{"name": ..., "path": ...}]}'
            )
        repos: list[Repository] = []
        for i, entry in enumerate(data["repos"]):
            ctx = f"repository registry entry #{i + 1}"
            if not isinstance(entry, dict):
                raise InvalidDataError(f"{ctx}: must be an object")
            name = validate_name(
                cast("str", entry.get("name")), f"{ctx}: repository name"
            )
            path = entry.get("path")
            if not isinstance(path, str) or not path:
                raise InvalidDataError(f"{ctx}: 'path' must be a non-empty string")
            repos.append(Repository(name=name, path=path))
        return repos

    def save_repos(self, repos: list[Repository]) -> None:
        data = {"repos": [{"name": r.name, "path": r.path} for r in repos]}
        self.write_json_atomic(self.repos_path, data, "repository registry")

    # --------------------------------------------------------------- installed
    def load_installed(self) -> dict[str, InstalledRecord]:
        if not self.installed_path.exists():
            return {}
        data = self.read_json(self.installed_path, "installed state")
        if not isinstance(data, dict):
            raise InvalidDataError(
                f"installed state at {self.installed_path} must contain a JSON object"
            )
        installed: dict[str, InstalledRecord] = {}
        for key, value in data.items():
            record = InstalledRecord.from_dict(value, f"installed state entry {key!r}")
            if record.name != key:
                raise InvalidDataError(
                    f"installed state entry {key!r} has mismatched name {record.name!r}"
                )
            installed[key] = record
        return installed

    def save_installed(self, installed: dict[str, InstalledRecord]) -> None:
        data = {name: rec.to_dict() for name, rec in installed.items()}
        self.write_json_atomic(self.installed_path, data, "installed state")
