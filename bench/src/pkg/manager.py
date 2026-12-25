"""High-level operations behind every CLI command.

The Manager never runs shell commands, never touches the network, and
only ever writes beneath the configured data directory.
"""

from __future__ import annotations

from pathlib import Path

from packaging.specifiers import SpecifierSet

from .errors import (
    ConfigError,
    InvalidDataError,
    OperationError,
    PackageNotFoundError,
    RemoveBlockedError,
    RepositoryNotFoundError,
)
from .models import (
    InstalledRecord,
    Package,
    Repository,
    validate_name,
    validate_version,
)
from .output import Output
from .resolver import Candidate, ResolutionSession
from .store import Store

#: Documented configuration keys, their types and defaults.
CONFIG_KEYS: dict[str, dict] = {
    "auto_cascade": {
        "type": "bool",
        "default": False,
        "help": "make 'pkg remove' behave as if --cascade was given",
    },
    "default_repo": {
        "type": "str",
        "default": None,
        "help": "restrict search/install/update to this repository",
    },
}

_TRUE = {"true", "yes", "on", "1"}
_FALSE = {"false", "no", "off", "0"}


class Manager:
    def __init__(self, store: Store, out: Output) -> None:
        self.store = store
        self.out = out

    # ================================================================== config
    def _config(self) -> dict:
        try:
            return self.store.load_config()
        except InvalidDataError as exc:
            raise ConfigError(
                f"{exc} - fix the file, run 'pkg doctor --fix', or delete it"
            ) from exc

    def _config_value(self, key: str):
        cfg = self._config()
        if key not in CONFIG_KEYS:
            raise ConfigError(
                f"unknown configuration key {key!r}; known keys: {', '.join(sorted(CONFIG_KEYS))}"
            )
        if key not in cfg:
            return CONFIG_KEYS[key]["default"]
        value = cfg[key]
        expected = CONFIG_KEYS[key]["type"]
        ok = (
            isinstance(value, bool)
            if expected == "bool"
            else (value is None or isinstance(value, str))
        )
        if not ok:
            raise ConfigError(
                f"configuration key {key!r} must be of type {expected}, "
                f"got {type(value).__name__} (in {self.store.config_path})"
            )
        return value

    def config_get(self, key: str) -> dict:
        return {"key": key, "value": self._config_value(key)}

    def config_set(self, key: str, raw_value: str) -> dict:
        if key not in CONFIG_KEYS:
            raise ConfigError(
                f"unknown configuration key {key!r}; known keys: {', '.join(sorted(CONFIG_KEYS))}"
            )
        expected = CONFIG_KEYS[key]["type"]
        if expected == "bool":
            folded = raw_value.strip().casefold()
            if folded not in _TRUE | _FALSE:
                raise ConfigError(
                    f"invalid value {raw_value!r} for {key!r}: expected a boolean "
                    "(true/false/yes/no/on/off/1/0)"
                )
            value = folded in _TRUE
        else:  # str
            if key == "default_repo":
                validate_name(raw_value, "repository name")
                registered = {r.name for r in self.store.load_repos()}
                if raw_value not in registered:
                    raise ConfigError(
                        f"cannot set default_repo to {raw_value!r}: repository is not registered"
                    )
            value = raw_value
        cfg = self._config()
        cfg[key] = value
        self.store.save_config(cfg)
        self.out.diag(f"wrote configuration to {self.store.config_path}")
        return {"key": key, "value": value}

    def config_unset(self, key: str) -> dict:
        if key not in CONFIG_KEYS:
            raise ConfigError(
                f"unknown configuration key {key!r}; known keys: {', '.join(sorted(CONFIG_KEYS))}"
            )
        cfg = self._config()
        existed = key in cfg
        cfg.pop(key, None)
        self.store.save_config(cfg)
        return {"key": key, "value": CONFIG_KEYS[key]["default"], "existed": existed}

    # =================================================================== repos
    def _registered(self) -> list[Repository]:
        return self.store.load_repos()

    def _effective_repos(self) -> list[Repository]:
        repos = self._registered()
        default = self._config_value("default_repo")
        if default is None:
            return repos
        for repo in repos:
            if repo.name == default:
                return [repo]
        self.out.warn(
            f"configured default_repo {default!r} is not registered; using all repositories"
        )
        return repos

    def _load_metadata(self, path: Path, label: str) -> list[Package]:
        metadata_path = path / "metadata.json"
        if not metadata_path.is_file():
            raise InvalidDataError(f"{label} has no metadata.json at {metadata_path}")
        try:
            data = self.store.read_json(metadata_path, f"metadata of {label}")
        except FileNotFoundError as exc:
            raise InvalidDataError(
                f"{label} has no metadata.json at {metadata_path}"
            ) from exc
        if not isinstance(data, dict) or not isinstance(data.get("packages"), list):
            raise InvalidDataError(
                f"metadata of {label} at {metadata_path} must be a JSON object with a 'packages' list"
            )
        return [
            Package.from_dict(entry, f"{label}: package #{i + 1}")
            for i, entry in enumerate(data["packages"])
        ]

    def _index(self) -> dict[str, list[Candidate]]:
        """name -> newest-first candidates, registration-order precedence."""
        from packaging.version import Version

        index: dict[str, list[Candidate]] = {}
        seen: set[tuple[str, str]] = set()
        for repo in self._effective_repos():
            self.out.diag(f"reading repository {repo.name!r} from {repo.path}")
            for pkg in self._load_metadata(
                Path(repo.path), f"repository {repo.name!r}"
            ):
                key = (pkg.name, pkg.version)
                if key in seen:
                    continue
                seen.add(key)
                index.setdefault(pkg.name, []).append(
                    Candidate(package=pkg, repo=repo.name)
                )
        for candidates in index.values():
            candidates.sort(key=lambda c: Version(c.package.version), reverse=True)
        return index

    def repo_add(self, paths: list[str], name: str | None) -> dict:
        repos = self._registered()
        added: list[dict] = []
        for raw in paths:
            path = Path(raw).expanduser().resolve()
            if not path.is_dir():
                raise OperationError(
                    f"repository path {str(path)!r} is not a directory"
                )
            if name is not None:
                validate_name(name, "repository name")
                repo_name = name
            else:
                try:
                    repo_name = validate_name(path.name, "repository name")
                except InvalidDataError as exc:
                    raise InvalidDataError(
                        f"{exc}; pass an explicit --name when adding this path"
                    ) from exc
            existing_names = {r.name for r in repos}
            existing_paths = {r.path for r in repos}
            if repo_name in existing_names:
                raise OperationError(f"repository {repo_name!r} is already registered")
            if str(path) in existing_paths:
                raise OperationError(
                    f"path {str(path)!r} is already registered as a repository"
                )
            # validate metadata before registering anything
            packages = self._load_metadata(path, f"repository {repo_name!r}")
            self.out.diag(
                f"repository {repo_name!r} provides {len(packages)} package(s)"
            )
            repo = Repository(name=repo_name, path=str(path))
            repos.append(repo)
            added.append({"name": repo_name, "path": str(path)})
        self.store.save_repos(repos)
        return {"added": added}

    def repo_remove(self, names: list[str]) -> dict:
        repos = self._registered()
        known = {r.name for r in repos}
        unknown = [n for n in names if n not in known]
        if unknown:
            raise RepositoryNotFoundError(
                f"repository {unknown[0]!r} is not registered"
            )
        removed = sorted(set(names))
        remaining = [r for r in repos if r.name not in set(names)]
        self.store.save_repos(remaining)
        return {"removed": removed}

    def repo_list(self) -> dict:
        repos = sorted(self._registered(), key=lambda r: r.name)
        return {"repos": [{"name": r.name, "path": r.path} for r in repos]}

    # ================================================================== search
    def search(self, query: str, repo_filters: tuple[str, ...] = ()) -> dict:
        repos = self._registered()
        if repo_filters:
            unknown = sorted(set(repo_filters) - {r.name for r in repos})
            if unknown:
                raise RepositoryNotFoundError(
                    f"repository {unknown[0]!r} is not registered"
                )
            wanted = set(repo_filters)
            repos = [r for r in repos if r.name in wanted]
        else:
            repos = self._effective_repos()
        needle = query.casefold()
        matches: set[tuple[str, str, str, str]] = set()
        for repo in repos:
            for pkg in self._load_metadata(
                Path(repo.path), f"repository {repo.name!r}"
            ):
                if (
                    needle in pkg.name.casefold()
                    or needle in pkg.description.casefold()
                ):
                    matches.add((pkg.name, pkg.version, pkg.description, repo.name))
        ordered = [
            {"name": m[0], "version": m[1], "description": m[2], "repo": m[3]}
            for m in sorted(matches)
        ]
        return {"query": query, "matches": ordered}

    # ================================================================= install
    def install(self, names: list[str], version: str | None, dry_run: bool) -> dict:
        roots = [(validate_name(n, "package name"), version) for n in names]
        if version is not None:
            validate_version(version, "version passed to --version")
        installed = self.store.load_installed()
        index = self._index()
        session = ResolutionSession(index, installed, diag=self.out.diag)
        for name, ver in roots:
            spec = SpecifierSet(f"=={ver}") if ver is not None else SpecifierSet("")
            session.add_root(name, spec, source="the command line")
        plan = session.plan()
        changed = [e for e in plan if e.action != "keep"]
        if not dry_run and changed:
            for entry in changed:
                installed[entry.name] = InstalledRecord(
                    name=entry.name,
                    version=entry.version,
                    repo=entry.repo,
                    dependencies=list(entry.dependencies),
                )
            self.store.save_installed(installed)
            self.out.diag(f"wrote installed state to {self.store.installed_path}")
        return {
            "dry_run": dry_run,
            "changed": len(changed),
            "plan": [e.to_dict() for e in plan],
        }

    # ================================================================== remove
    def _dependents_map(
        self, installed: dict[str, InstalledRecord]
    ) -> dict[str, set[str]]:
        dependents: dict[str, set[str]] = {}
        for name, record in installed.items():
            for dep in record.dependencies:
                dependents.setdefault(dep, set()).add(name)
        return dependents

    def remove(self, names: list[str], cascade: bool, dry_run: bool) -> dict:
        targets = {validate_name(n, "package name") for n in names}
        installed = self.store.load_installed()
        missing = sorted(n for n in targets if n not in installed)
        if missing:
            raise PackageNotFoundError(f"package {missing[0]!r} is not installed")
        if not cascade:
            cascade = bool(self._config_value("auto_cascade"))
        dependents = self._dependents_map(installed)
        if cascade:
            # transitively pull in every installed package that depends on a target
            while True:
                additions = {
                    name
                    for name, record in installed.items()
                    if name not in targets
                    and any(dep in targets for dep in record.dependencies)
                }
                if not additions:
                    break
                targets |= additions
        else:
            blocked: dict[str, list[str]] = {}
            for target in sorted(targets):
                users = sorted(
                    d for d in dependents.get(target, ()) if d not in targets
                )
                if users:
                    blocked[target] = users
            if blocked:
                target, users = next(iter(blocked.items()))
                exc = RemoveBlockedError(
                    f"cannot remove {target!r}: it is required by installed package(s) "
                    + ", ".join(repr(u) for u in users)
                )
                exc.hint = "remove the dependent packages first, or pass --cascade"
                raise exc
        removed = sorted(targets)
        if not dry_run:
            for name in removed:
                del installed[name]
            self.store.save_installed(installed)
            self.out.diag(f"wrote installed state to {self.store.installed_path}")
        return {"dry_run": dry_run, "removed": removed}

    # ================================================================= update
    def update(self, name: str | None, dry_run: bool) -> dict:
        installed = self.store.load_installed()
        if name is not None:
            validate_name(name, "package name")
            if name not in installed:
                raise PackageNotFoundError(f"package {name!r} is not installed")
            targets = [name]
        else:
            targets = sorted(installed)
        index = self._index()
        roots: list[tuple[str, SpecifierSet]] = []
        unavailable: list[str] = []
        for target in targets:
            candidates = index.get(target, [])
            if not candidates:
                if name is not None:
                    raise PackageNotFoundError(
                        f"package {target!r} is not available in any registered repository"
                    )
                self.out.warn(
                    f"{target!r} is not available in any repository; skipping"
                )
                unavailable.append(target)
                continue
            newest = candidates[0].package.version
            roots.append((target, SpecifierSet(f"=={newest}")))
        session = ResolutionSession(index, installed, diag=self.out.diag)
        for target, spec in roots:
            session.add_root(target, spec, source="pkg update")
        plan = session.plan()
        changed = [e for e in plan if e.action != "keep"]
        updated = [
            {"name": e.name, "from": e.previous, "to": e.version}
            for e in sorted(changed, key=lambda e: e.name)
        ]
        up_to_date = sorted(set(targets) - {e.name for e in changed})
        if not dry_run and changed:
            for entry in changed:
                installed[entry.name] = InstalledRecord(
                    name=entry.name,
                    version=entry.version,
                    repo=entry.repo,
                    dependencies=list(entry.dependencies),
                )
            self.store.save_installed(installed)
            self.out.diag(f"wrote installed state to {self.store.installed_path}")
        return {
            "dry_run": dry_run,
            "updated": updated,
            "up_to_date": up_to_date,
            "unavailable": sorted(unavailable),
        }

    # =================================================================== info
    def info(self, name: str) -> dict:
        validate_name(name, "package name")
        installed = self.store.load_installed()
        index = self._index()
        record = installed.get(name)
        if record is not None:
            candidates = index.get(name, [])
            match = next(
                (c for c in candidates if c.package.version == record.version), None
            )
            if match is not None:
                pkg, _ = match.package, match.repo
                description = pkg.description
                dependencies = [
                    {"name": d.name, "specifier": d.specifier} for d in pkg.dependencies
                ]
                optional = [
                    {
                        "name": d.name,
                        "specifier": d.specifier,
                        "satisfied": d.name in installed,
                    }
                    for d in pkg.optional_dependencies
                ]
            else:
                description = ""
                dependencies = []
                optional = []
                self.out.warn(
                    f"{name} {record.version} is installed but not found in any repository"
                )
            latest = candidates[0].package.version if candidates else None
            return {
                "name": name,
                "version": record.version,
                "repo": record.repo,
                "description": description,
                "dependencies": dependencies,
                "optional_dependencies": optional,
                "installed": True,
                "latest_available": latest,
            }
        candidates = index.get(name, [])
        if not candidates:
            raise PackageNotFoundError(
                f"package {name!r} was not found in any repository"
            )
        best = candidates[0]
        return {
            "name": name,
            "version": best.package.version,
            "repo": best.repo,
            "description": best.package.description,
            "dependencies": [
                {"name": d.name, "specifier": d.specifier}
                for d in best.package.dependencies
            ],
            "optional_dependencies": [
                {
                    "name": d.name,
                    "specifier": d.specifier,
                    "satisfied": d.name in installed,
                }
                for d in best.package.optional_dependencies
            ],
            "installed": False,
            "latest_available": best.package.version,
        }

    # ================================================================= doctor
    def doctor(self, fix: bool) -> dict:
        issues: list[dict] = []

        def issue(check: str, message: str, fixed: bool) -> None:
            issues.append({"check": check, "message": message, "fixed": fixed})

        # 1. data directory
        if not self.store.data_dir.is_dir():
            if fix:
                self.store.ensure_dir()
                issue(
                    "data_dir",
                    f"data directory {str(self.store.data_dir)!r} did not exist; created",
                    True,
                )
            else:
                issue(
                    "data_dir",
                    f"data directory {str(self.store.data_dir)!r} does not exist",
                    False,
                )

        # 2. configuration file
        config: dict | None = None
        if self.store.config_path.exists():
            try:
                config = self.store.load_config()
            except InvalidDataError as exc:
                if fix:
                    self.store.save_config({})
                    issue("config", f"{exc}; reset the config file to defaults", True)
                else:
                    issue("config", str(exc), False)
        if config is not None:
            for key in sorted(k for k in config if k not in CONFIG_KEYS):
                issue(
                    "config_unknown_key",
                    f"unknown configuration key {key!r} (ignored)",
                    False,
                )
            for key in sorted(CONFIG_KEYS):
                if key in config:
                    expected = CONFIG_KEYS[key]["type"]
                    value = config[key]
                    ok = (
                        isinstance(value, bool)
                        if expected == "bool"
                        else (value is None or isinstance(value, str))
                    )
                    if not ok:
                        issue(
                            "config_invalid_value",
                            f"configuration key {key!r} must be of type {expected}, "
                            f"got {type(value).__name__}",
                            False,
                        )

        # 3. repository registry
        try:
            repos = self.store.load_repos()
        except InvalidDataError as exc:
            issue(
                "repos_registry",
                f"{exc} (not auto-fixed; edit or delete the file)",
                False,
            )
            return {"healthy": False, "issues": issues}

        # 4. individual repositories
        survivors: list[Repository] = []
        for repo in repos:
            path = Path(repo.path)
            if not path.is_dir():
                if fix:
                    issue(
                        "repo",
                        f"repository {repo.name!r}: path does not exist; unregistered",
                        True,
                    )
                else:
                    issue(
                        "repo",
                        f"repository {repo.name!r}: path {repo.path!r} does not exist",
                        False,
                    )
                continue
            try:
                self._load_metadata(path, f"repository {repo.name!r}")
            except InvalidDataError as exc:
                if fix:
                    issue("repo", f"{exc}; unregistered", True)
                else:
                    issue("repo", str(exc), False)
                continue
            survivors.append(repo)
        if fix and len(survivors) != len(repos):
            self.store.save_repos(survivors)
            self.out.diag("rewrote the repository registry without broken entries")

        # 5. installed state
        try:
            installed = self.store.load_installed()
        except InvalidDataError as exc:
            issue(
                "installed_state",
                f"{exc} (not auto-fixed; edit or delete the file)",
                False,
            )
            return {"healthy": not issues, "issues": issues}

        available: set[tuple[str, str]] = set()
        for repo in survivors:
            for pkg in self._load_metadata(
                Path(repo.path), f"repository {repo.name!r}"
            ):
                available.add((pkg.name, pkg.version))
        for name in sorted(installed):
            record = installed[name]
            if (record.name, record.version) not in available:
                issue(
                    "orphaned",
                    f"installed package {name} {record.version} does not exist in any repository",
                    False,
                )
            for dep in sorted(record.dependencies):
                if dep not in installed:
                    issue(
                        "installed_dependency",
                        f"installed package {name!r} depends on {dep!r} which is not installed",
                        False,
                    )

        healthy = all(i["fixed"] for i in issues)
        return {"healthy": healthy, "issues": issues}