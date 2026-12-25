"""Data models and validation.

All untrusted local data (repository metadata, installed state, config)
is validated through this module before the application acts on it.
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field

from packaging.specifiers import InvalidSpecifier, SpecifierSet
from packaging.version import InvalidVersion, Version

from .errors import InvalidDataError

#: Unicode-aware identifier: letters, digits, underscore, dot, hyphen.
#: Spaces are deliberately rejected in names; use them in paths instead.
_NAME_RE = re.compile(r"^[\w][\w.-]*$", re.UNICODE)
_MAX_NAME_LEN = 200


def validate_name(name: str, what: str = "name") -> str:
    if not isinstance(name, str) or not _NAME_RE.match(name):
        raise InvalidDataError(
            f"invalid {what} {name!r}: must start with a letter, digit or "
            "underscore and contain only word characters, dots or hyphens"
        )
    if len(name) > _MAX_NAME_LEN:
        raise InvalidDataError(f"invalid {what} {name!r}: too long")
    return name


def validate_version(version: str, what: str = "version") -> str:
    if not isinstance(version, str):
        raise InvalidDataError(
            f"invalid {what}: expected a string, got {type(version).__name__}"
        )
    try:
        Version(version)
    except InvalidVersion as exc:
        raise InvalidDataError(f"invalid {what} {version!r}: {exc}") from exc
    return version


def validate_specifier(specifier: str, what: str = "specifier") -> SpecifierSet:
    if not isinstance(specifier, str):
        raise InvalidDataError(
            f"invalid {what}: expected a string, got {type(specifier).__name__}"
        )
    try:
        return SpecifierSet(specifier)
    except InvalidSpecifier as exc:
        raise InvalidDataError(f"invalid {what} {specifier!r}: {exc}") from exc


@dataclass(frozen=True)
class Dependency:
    name: str
    specifier: str  # PEP 440 specifier set, "" means any version

    @classmethod
    def from_dict(cls, data: object, context: str) -> Dependency:
        if not isinstance(data, dict):
            raise InvalidDataError(
                f"{context}: dependency must be an object, got {type(data).__name__}"
            )
        name = validate_name(data.get("name", "None"), f"{context}: dependency name")
        return cls(name=name, specifier=str(data.get("specifier", "")))


@dataclass
class Package:
    name: str
    version: str
    description: str = ""
    dependencies: list[Dependency] = field(default_factory=list)
    optional_dependencies: list[Dependency] = field(default_factory=list)

    @classmethod
    def from_dict(cls, data: object, context: str) -> Package:
        if not isinstance(data, dict):
            raise InvalidDataError(
                f"{context}: package entry must be an object, got {type(data).__name__}"
            )
        name = validate_name(data.get("name", "None"), f"{context}: package name")
        version = validate_version(
            data.get("version", "None"), f"{context}: version of package {name!r}"
        )
        deps: list[Dependency] = []
        for i, raw in enumerate(data.get("dependencies", []) or []):
            deps.append(
                Dependency.from_dict(raw, f"{context}: dependency #{i + 1} of {name!r}")
            )
        opt: list[Dependency] = []
        for i, raw in enumerate(data.get("optional_dependencies", []) or []):
            opt.append(
                Dependency.from_dict(
                    raw, f"{context}: optional dependency #{i + 1} of {name!r}"
                )
            )
        description = data.get("description", "")
        if not isinstance(description, str):
            raise InvalidDataError(
                f"{context}: description of {name!r} must be a string"
            )
        return cls(
            name=name,
            version=version,
            description=description,
            dependencies=deps,
            optional_dependencies=opt,
        )

    def to_dict(self) -> dict:
        return {
            "name": self.name,
            "version": self.version,
            "description": self.description,
            "dependencies": [
                {"name": d.name, "specifier": d.specifier} for d in self.dependencies
            ],
            "optional_dependencies": [
                {"name": d.name, "specifier": d.specifier}
                for d in self.optional_dependencies
            ],
        }


@dataclass(frozen=True)
class Repository:
    name: str
    path: str  # absolute path, stored as text for stable JSON round-trips


@dataclass
class InstalledRecord:
    name: str
    version: str
    repo: str
    dependencies: list[str] = field(
        default_factory=list
    )  # names of required deps at install time

    @classmethod
    def from_dict(cls, data: object, context: str) -> InstalledRecord:
        if not isinstance(data, dict):
            raise InvalidDataError(
                f"{context}: installed record must be an object, got {type(data).__name__}"
            )
        name = validate_name(data.get("name", "None"), f"{context}: package name")
        version = validate_version(
            data.get("version", "None"), f"{context}: version of {name!r}"
        )
        repo = data.get("repo", "")
        if not isinstance(repo, str) or not repo:
            raise InvalidDataError(
                f"{context}: record for {name!r} needs a non-empty 'repo'"
            )
        deps = data.get("dependencies", []) or []
        if not isinstance(deps, list) or not all(isinstance(d, str) for d in deps):
            raise InvalidDataError(
                f"{context}: 'dependencies' of {name!r} must be a list of names"
            )
        return cls(name=name, version=version, repo=repo, dependencies=list(deps))

    def to_dict(self) -> dict:
        return {
            "name": self.name,
            "version": self.version,
            "repo": self.repo,
            "dependencies": sorted(self.dependencies),
        }
