"""Unit tests for the resolution engine."""

from __future__ import annotations

import pytest
from packaging.specifiers import SpecifierSet

from pkg.errors import (
    DependencyCycleError,
    DependencyMissingError,
    PackageNotFoundError,
    VersionConflictError,
)
from pkg.models import Dependency, InstalledRecord, Package
from pkg.resolver import Candidate, ResolutionSession


def pkg(name, version, deps=(), optional=()):
    return Package(
        name=name,
        version=version,
        description="",
        dependencies=[Dependency(name=d[0], specifier=d[1]) for d in deps],
        optional_dependencies=[Dependency(name=d[0], specifier=d[1]) for d in optional],
    )


def index_of(*packages, repo="main"):
    index: dict[str, list[Candidate]] = {}
    for p in packages:
        index.setdefault(p.name, []).append(Candidate(p, repo))
    for cands in index.values():
        cands.sort(
            key=lambda c: __import__("packaging").version.Version(c.package.version),
            reverse=True,
        )
    return index


def installed_of(**records):
    return {
        name: InstalledRecord(
            name=name, version=version, repo="main", dependencies=deps
        )
        for name, (version, deps) in records.items()
    }


def test_newest_version_wins():
    index = index_of(pkg("a", "1.0.0"), pkg("a", "2.0.0"), pkg("a", "1.9.9"))
    session = ResolutionSession(index, {})
    session.add_root("a", SpecifierSet(">=1.0.0"))
    plan = session.plan()
    assert [e.version for e in plan] == ["2.0.0"]
    assert plan[0].action == "install"


def test_constraints_prune_candidates():
    index = index_of(pkg("a", "1.0.0"), pkg("a", "2.0.0"))
    session = ResolutionSession(index, {})
    session.add_root("a", SpecifierSet("<2.0.0"))
    assert session.plan()[0].version == "1.0.0"


def test_installed_version_satisfying_constraints_is_kept():
    index = index_of(pkg("a", "2.0.0"))
    installed = installed_of(a=("1.0.0", []))
    session = ResolutionSession(index, installed)
    session.add_root("a", SpecifierSet(">=1.0.0"))
    plan = session.plan()
    assert plan[0].action == "keep"
    assert plan[0].version == "1.0.0"


def test_installed_version_violating_constraints_is_upgraded():
    index = index_of(pkg("a", "2.0.0"))
    installed = installed_of(a=("1.0.0", []))
    session = ResolutionSession(index, installed)
    session.add_root("a", SpecifierSet(">=2.0.0"))
    plan = session.plan()
    assert plan[0].action == "upgrade"
    assert plan[0].previous == "1.0.0"


def test_explicit_older_version_downgrades():
    index = index_of(pkg("a", "2.0.0"), pkg("a", "1.0.0"))
    installed = installed_of(a=("2.0.0", []))
    session = ResolutionSession(index, installed)
    session.add_root("a", SpecifierSet("==1.0.0"))
    plan = session.plan()
    assert plan[0].action == "downgrade"
    assert plan[0].version == "1.0.0"


def test_dependency_pulled_in_transitively():
    index = index_of(
        pkg("lib", "3.0.0"), pkg("app", "1.0.0", deps=[("lib", ">=2.0.0")])
    )
    session = ResolutionSession(index, {})
    session.add_root("app", SpecifierSet(""))
    plan = session.plan()
    assert [e.name for e in plan] == ["app", "lib"]
    assert plan[1].version == "3.0.0"


def test_conflict_between_two_dependents_is_reported():
    # b 1.0 needs a<2, c 1.0 needs a>=2 - greedy order: whoever selects first wins,
    # the second must surface a clear conflict.
    index = index_of(
        pkg("a", "1.0.0"),
        pkg("a", "2.0.0"),
        pkg("b", "1.0.0", deps=[("a", "<2.0.0")]),
        pkg("c", "1.0.0", deps=[("a", ">=2.0.0")]),
    )
    session = ResolutionSession(index, {})
    session.add_root("b", SpecifierSet(""))
    with pytest.raises(VersionConflictError) as excinfo:
        session.add_root("c", SpecifierSet(""))
    assert "version conflict" in str(excinfo.value)


def test_cycle_is_detected_and_reported():
    index = index_of(
        pkg("x", "1.0.0", deps=[("y", ">=1.0.0")]),
        pkg("y", "1.0.0", deps=[("x", ">=1.0.0")]),
    )
    session = ResolutionSession(index, {})
    with pytest.raises(DependencyCycleError) as excinfo:
        session.add_root("x", SpecifierSet(""))
    assert "x -> y -> x" in str(excinfo.value)


def test_missing_dependency_error_mentions_requirer():
    index = index_of(pkg("app", "1.0.0", deps=[("ghost", ">=1.0.0")]))
    session = ResolutionSession(index, {})
    with pytest.raises(DependencyMissingError) as excinfo:
        session.add_root("app", SpecifierSet(""))
    assert "'ghost'" in str(excinfo.value)
    assert "app" in str(excinfo.value)


def test_missing_root_is_package_not_found():
    session = ResolutionSession(index_of(pkg("a", "1.0.0")), {})
    with pytest.raises(PackageNotFoundError):
        session.add_root("ghost", SpecifierSet(""))


def test_optional_dependencies_are_reported_not_resolved():
    index = index_of(
        pkg("core", "1.0.0"),
        pkg("app", "1.0.0", optional=[("core", ">=1.0.0")]),
    )
    session = ResolutionSession(index, {})
    session.add_root("app", SpecifierSet(""))
    plan = session.plan()
    assert [e.name for e in plan] == ["app"]  # 'core' was NOT installed
    assert plan[0].optional == [
        {"name": "core", "specifier": ">=1.0.0", "satisfied": False}
    ]


def test_optional_dependency_satisfied_by_install_in_same_session():
    index = index_of(
        pkg("core", "1.0.0"),
        pkg("app", "1.0.0", deps=[("core", ">=1.0.0")]),
        pkg("tool", "1.0.0", optional=[("core", ">=1.0.0")]),
    )
    session = ResolutionSession(index, {})
    session.add_root("app", SpecifierSet(""))
    session.add_root("tool", SpecifierSet(""))
    tool = next(e for e in session.plan() if e.name == "tool")
    assert tool.optional[0]["satisfied"] is True


def test_repo_precedence_first_registration_wins():
    p1 = pkg("a", "1.0.0")
    p2 = pkg("a", "1.0.0")
    p2.description = "from second repo"
    index: dict[str, list[Candidate]] = {
        "a": [Candidate(p2, "second"), Candidate(p1, "first")]
    }
    session = ResolutionSession(index, {})
    session.add_root("a", SpecifierSet(""))
    # order in the index list is the precedence; resolver picks the first match
    assert session.plan()[0].repo == "second"


def test_kept_package_replaced_when_new_conflicting_constraint_arrives():
    index = index_of(pkg("a", "2.0.0"), pkg("a", "1.5.0"))
    installed = installed_of(a=("1.0.0", []))
    session = ResolutionSession(index, installed)
    session.add_root("a", SpecifierSet(">=1.0.0"))  # kept at 1.0.0
    session.add_root("a", SpecifierSet(">=1.5.0"))  # forces replacement
    plan = session.plan()
    assert [e.action for e in plan] == ["upgrade"]
    assert plan[0].version == "2.0.0"