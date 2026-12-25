"""Error hierarchy with stable, documented exit codes.

Exit codes used by the CLI:

===  ===  =================================================================
Code Type                 Meaning
===  ===  =================================================================
0    -                    success
2    usage error          bad command line (unknown command/option, bad
                          arguments) - reported by Click
10   not found            package or repository does not exist
11   conflict             unsatisfiable version constraints, dependency
                          cycles, removing a package others depend on
12   dependency missing   a required dependency exists in no repository
13   config error         unknown/invalid configuration key or value,
                          malformed config file
20   operation failure    anything else: invalid data files, invalid
                          names/versions given as values, invalid repo
                          metadata, I/O problems, doctor findings
===  ===  =================================================================
"""

from __future__ import annotations


class PkgError(Exception):
    """Base class for all application errors raised by pkg."""

    exit_code = 20
    error_type = "operation_error"
    #: optional extra line shown in human mode (stderr).
    hint: str | None = None


class InvalidDataError(PkgError):
    """Untrusted local data or a value failed validation."""

    exit_code = 20
    error_type = "invalid_data"


class PackageNotFoundError(PkgError):
    exit_code = 10
    error_type = "package_not_found"


class RepositoryNotFoundError(PkgError):
    exit_code = 10
    error_type = "repository_not_found"


class VersionConflictError(PkgError):
    exit_code = 11
    error_type = "version_conflict"


class DependencyCycleError(PkgError):
    exit_code = 11
    error_type = "dependency_cycle"


class RemoveBlockedError(PkgError):
    """Other installed packages depend on the removal target."""

    exit_code = 11
    error_type = "remove_blocked"


class DependencyMissingError(PkgError):
    exit_code = 12
    error_type = "dependency_missing"


class ConfigError(PkgError):
    exit_code = 13
    error_type = "config_error"


class OperationError(PkgError):
    exit_code = 20
    error_type = "operation_error"