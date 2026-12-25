"""Application wiring: data directory, store, manager, output."""

from __future__ import annotations

import os
from pathlib import Path

from .errors import PkgError
from .manager import Manager
from .output import Output
from .store import Store

DEFAULT_DATA_DIR = Path.home() / ".pkg"


def resolve_data_dir(value: str | None) -> Path:
    """--data-dir beats $PKG_DATA_DIR beats the user-local default."""
    if value:
        return Path(value).expanduser().resolve()
    env = os.environ.get("PKG_DATA_DIR", "").strip()
    if env:
        return Path(env).expanduser().resolve()
    return DEFAULT_DATA_DIR


class App:
    def __init__(self, data_dir: Path) -> None:
        self.data_dir = data_dir
        self.out = Output()
        self.store = Store(data_dir)
        self.manager = Manager(self.store, self.out)

    @classmethod
    def create(
        cls,
        data_dir: str | None,
        json_mode: bool = False,
        verbose: bool = False,
        dry_run: bool = False,
    ) -> App:
        app = cls(resolve_data_dir(data_dir))
        app.out.set_flags(json_mode=json_mode, verbose=verbose, dry_run=dry_run)
        return app

    def set_flags(
        self,
        json_mode: bool | None = None,
        verbose: bool | None = None,
        dry_run: bool | None = None,
    ) -> None:
        self.out.set_flags(json_mode=json_mode, verbose=verbose, dry_run=dry_run)

    def report_error(self, exc: PkgError) -> None:
        self.out.error(exc)