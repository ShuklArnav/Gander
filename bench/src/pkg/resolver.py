"""Dependency resolution.

Deterministic rules (no backtracking, documented in the README):

- Versions and constraints are PEP 440 (``packaging``); comparison is
  standard semantic ordering.  ``""`` as a specifier means "any version".
- Candidate versions are tried newest-first.
- Repositories are searched in registration order; the first repository
  providing a (name, version) pair wins.
- An installed package whose version satisfies all accumulated
  constraints is kept unchanged.
- If the installed version violates a constraint, the newest repository
  version satisfying all constraints replaces it (this may upgrade *or*
  downgrade; replacement is always reported explicitly).
- Optional dependencies are never installed; their status is reported
  in the install plan.
- Requirement cycles are reported as errors, never silently traversed.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from packaging.specifiers import SpecifierSet
from packaging.version import Version

from .errors import (
    DependencyCycleError,
    DependencyMissingError,
    PackageNotFoundError,
    VersionConflictError,
)
from .models import Dependency, InstalledRecord, Package


@dataclass(frozen=True)
class Candidate:
    package: Package
    repo: str


@dataclass
class PlanEntry:
    name: str
    version: str
    repo: str
    action: str  # "install" | "upgrade" | "downgrade" | "keep"
    previous: str | None = None
    dependencies: list[str] = field(default_factory=list)
    optional: list[dict] = field(default_factory=list)

    def to_dict(self) -> dict:
        return {
            "name": self.name,
            "version": self.version,
            "repo": self.repo,
            "action": self.action,
            "previous": self.previous,
            "dependencies": sorted(self.dependencies),
            "optional_dependencies": [
                {
                    "name": d["name"],
                    "specifier": d["specifier"],
                    "satisfied": d["satisfied"],
                }
                for d in self.optional
            ],
        }


def _fmt_specs(specs: list[tuple[SpecifierSet, str]]) -> str:
    parts = []
    for spec, source in specs:
        text = str(spec) if str(spec) else "any version"
        parts.append(f"{text} (required by {source})")
    return "; ".join(parts)


class ResolutionSession:
    """Resolve one or more root requirements against an index and installed set."""

    def __init__(
        self,
        index: dict[str, list[Candidate]],
        installed: dict[str, InstalledRecord],
        diag=None,
    ) -> None:
        self.index = index
        self.installed = installed
        self._diag = diag or (lambda _msg: None)
        self._constraints: dict[str, list[tuple[SpecifierSet, str]]] = {}
        self._chosen: dict[str, Candidate] = {}
        self._kept: set[str] = set()

    # ------------------------------------------------------------------ public
    def add_root(
        self, name: str, spec: SpecifierSet, source: str = "the command line"
    ) -> None:
        self._require(name, spec, source, chain=[], is_root=True)

    def plan(self) -> list[PlanEntry]:
        entries: list[PlanEntry] = []
        for name in sorted(set(self._chosen) | self._kept):
            if name in self._chosen:
                cand = self._chosen[name]
                pkg = cand.package
                previous = (
                    self.installed[name].version if name in self.installed else None
                )
                if previous is None:
                    action = "install"
                elif Version(pkg.version) > Version(previous):
                    action = "upgrade"
                else:
                    action = "downgrade"
                optional = [
                    self._optional_status(dep) for dep in pkg.optional_dependencies
                ]
                entries.append(
                    PlanEntry(
                        name=name,
                        version=pkg.version,
                        repo=cand.repo,
                        action=action,
                        previous=previous,
                        dependencies=[d.name for d in pkg.dependencies],
                        optional=optional,
                    )
                )
            else:
                rec = self.installed[name]
                entries.append(
                    PlanEntry(
                        name=name,
                        version=rec.version,
                        repo=rec.repo,
                        action="keep",
                        dependencies=list(rec.dependencies),
                    )
                )
        return entries

    # ---------------------------------------------------------------- internals
    def _current_version(self, name: str) -> str | None:
        if name in self._chosen:
            return self._chosen[name].package.version
        if name in self.installed:
            return self.installed[name].version
        return None

    def _optional_status(self, dep: Dependency) -> dict:
        target = self._current_version(dep.name)
        spec = SpecifierSet(dep.specifier)
        return {
            "name": dep.name,
            "specifier": dep.specifier,
            "satisfied": target is not None and spec.contains(Version(target)),
        }

    def _require(
        self,
        name: str,
        spec: SpecifierSet,
        source: str,
        chain: list[str],
        is_root: bool,
    ) -> None:
        if name in chain:
            raise DependencyCycleError(
                "dependency cycle detected: " + " -> ".join([*chain, name])
            )

        specs = self._constraints.setdefault(name, [])
        if str(spec) not in [str(s) for s, _ in specs]:
            specs.append((spec, source))

        current = self._current_version(name)
        if current is not None:
            if all(s.contains(Version(current)) for s, _ in specs):
                if (
                    name not in self._chosen
                    and name not in self._kept
                    and name in self.installed
                ):
                    self._kept.add(name)
                    self._diag(
                        f"keeping {name} {current} (installed and satisfies all requirements)"
                    )
                return
            if name in self._chosen:
                raise VersionConflictError(
                    f"version conflict for {name!r}: selected {current} but it does not satisfy "
                    f"{_fmt_specs(specs)}"
                )
            # installed version violates a constraint: fall through and replace it
            self._kept.discard(name)
            self._diag(
                f"installed {name} {current} does not satisfy {_fmt_specs(specs)}; replacing"
            )

        candidates = self.index.get(name, [])
        matching = [
            c
            for c in candidates
            if all(s.contains(Version(c.package.version)) for s, _ in specs)
        ]
        if not matching:
            self._fail(name, specs, chain, is_root, candidates)

        chosen = matching[0]
        self._chosen[name] = chosen
        self._diag(
            f"selecting {name} {chosen.package.version} from repository {chosen.repo!r}"
        )
        for dep in chosen.package.dependencies:
            self._require(
                dep.name,
                SpecifierSet(dep.specifier),
                f"{name} {chosen.package.version}",
                [*chain, name],
                is_root=False,
            )

    def _fail(
        self,
        name: str,
        specs: list[tuple[SpecifierSet, str]],
        chain: list[str],
        is_root: bool,
        candidates: list[Candidate],
    ) -> None:
        if not candidates:
            if is_root:
                raise PackageNotFoundError(
                    f"package {name!r} was not found in any repository"
                )
            requirer = f"{chain[-1]!r}" if chain else "another package"
            exc = DependencyMissingError(
                f"dependency {name!r} (required by {requirer}) was not found in any repository"
            )
            exc.hint = (
                f"add a repository that provides {name!r}, then re-run the install"
            )
            raise exc
        versions = ", ".join(c.package.version for c in candidates[:5])
        if len(candidates) > 5:
            versions += ", ..."
        raise VersionConflictError(
            f"version conflict for {name!r}: {_fmt_specs(specs)}; available versions: {versions}"
        )