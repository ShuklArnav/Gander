"""Click CLI for pkg.

Conventions:

- No abbreviation matching: unknown commands and options are rejected
  with a suggestion instead of being guessed.
- ``--dry-run`` / ``--verbose`` / ``--json`` are accepted both before and
  after the subcommand (``pkg --json search x`` and ``pkg search x --json``
  are equivalent).  Multiple occurrences are OR-ed together.
- Application errors carry the documented exit codes; Click usage errors
  exit with 2.
- In JSON mode stdout carries exactly one valid JSON document.
"""

from __future__ import annotations

import difflib
import functools
import re
import sys

import click

from . import __version__
from .app import App
from .errors import PkgError

CONTEXT_SETTINGS = {"help_option_names": ["-h", "--help"], "max_content_width": 100}


# --------------------------------------------------------------------------
# helpers
# --------------------------------------------------------------------------
class AliasedGroup(click.Group):
    """Group with explicit, unambiguous command aliases."""

    def __init__(self, *args, aliases=None, **kwargs):
        super().__init__(*args, **kwargs)
        self.aliases = dict(aliases or {})

    def get_command(self, ctx, cmd_name):
        return super().get_command(ctx, self.aliases.get(cmd_name, cmd_name))


class PkgCommand(click.Command):
    """Command that suggests the closest option for mistyped flags."""

    _OPT_RE = re.compile(r"--[\w][\w-]*")

    def parse_args(self, ctx, args):
        try:
            return super().parse_args(ctx, args)
        except click.UsageError as exc:
            message = str(exc)
            if "No such option" in message and "Did you mean" not in message:
                match = self._OPT_RE.search(message)
                if match:
                    known = [
                        opt
                        for p in self.params
                        for opt in list(p.opts) + list(p.secondary_opts)
                    ]
                    close = difflib.get_close_matches(
                        match.group(0), known, n=3, cutoff=0.6
                    )
                    if close:
                        raise click.UsageError(
                            f"{message}\nDid you mean: {', '.join(sorted(close))}?"
                        ) from exc
            raise


def handle_errors(f):
    """Catch PkgError, report it through the Output, exit with its code."""

    @functools.wraps(f)
    def wrapper(*args, **kwargs):
        try:
            return f(*args, **kwargs)
        except PkgError as exc:
            ctx = click.get_current_context()
            app: App | None = ctx.obj
            if app is None:
                click.echo(f"pkg: error: {exc}", err=True)
            else:
                app.report_error(exc)
            sys.exit(exc.exit_code)

    return wrapper


def _common_flags(f):
    f = click.option(
        "--dry-run",
        "dry_run",
        is_flag=True,
        help="Preview the operation; never change any state or file.",
    )(f)
    f = click.option(
        "--verbose",
        "-v",
        "verbose",
        is_flag=True,
        help="Print diagnostics to stderr.",
    )(f)
    f = click.option(
        "--json",
        "as_json",
        is_flag=True,
        help="Emit a single JSON document on stdout instead of human output.",
    )(f)
    return f


def command(group, name=None, **attrs):
    """click.command attached to `group`, with global flags and PkgError handling."""

    def deco(f):
        f = handle_errors(f)
        f = _common_flags(f)
        cmd = click.command(name, cls=PkgCommand, **attrs)(f)
        group.add_command(cmd)
        return cmd

    return deco


def _app(ctx: click.Context, as_json: bool, verbose: bool, dry_run: bool) -> App:
    app: App = ctx.obj
    app.set_flags(json_mode=as_json, verbose=verbose, dry_run=dry_run)
    return app


# --------------------------------------------------------------------------
# root group
# --------------------------------------------------------------------------
@click.group(
    cls=AliasedGroup,
    aliases={"rm": "remove"},
    no_args_is_help=True,
    context_settings=CONTEXT_SETTINGS,
)
@_common_flags
@click.option(
    "--data-dir",
    "data_dir",
    envvar="PKG_DATA_DIR",
    metavar="PATH",
    help="Data directory (default: $PKG_DATA_DIR, then ~/.pkg).",
)
@click.version_option(__version__, "-V", "--version", prog_name="pkg")
@click.pass_context
def cli(ctx, data_dir, as_json, verbose, dry_run):
    """pkg - a local package-manager simulator.

    All data is stored beneath a data directory that you control.  pkg
    never accesses the network and never modifies anything outside that
    directory.
    """
    try:
        app = App.create(data_dir, json_mode=as_json, verbose=verbose, dry_run=dry_run)
    except PkgError as exc:
        click.echo(f"pkg: error: {exc}", err=True)
        sys.exit(exc.exit_code)
    app.out.diag(f"data directory: {app.data_dir}")
    ctx.obj = app


# --------------------------------------------------------------------------
# pkg repo
# --------------------------------------------------------------------------
@cli.group(
    cls=AliasedGroup, aliases={"rm": "remove", "ls": "list"}, no_args_is_help=True
)
def repo():
    """Manage local repositories."""


@command(repo, "add")
@click.argument(
    "paths", nargs=-1, required=True, type=click.Path(exists=True, file_okay=False)
)
@click.option(
    "--name", metavar="NAME", help="Repository name (default: directory name)."
)
@click.pass_context
def repo_add(ctx, paths, name, as_json, verbose, dry_run):
    """Register one or more local repositories.

    Each repository is a directory containing a validated metadata.json.
    """
    app = _app(ctx, as_json, verbose, dry_run)
    if name and len(paths) > 1:
        raise click.UsageError("--name cannot be combined with multiple paths")
    result = app.manager.repo_add(list(paths), name)
    for entry in result["added"]:
        app.out.line(f"Added repository {entry['name']!r} ({entry['path']})")
    app.out.result(result)


@command(repo, "remove")
@click.argument("names", nargs=-1, required=True)
@click.pass_context
def repo_remove(ctx, names, as_json, verbose, dry_run):
    """Unregister repositories (their files on disk are untouched)."""
    app = _app(ctx, as_json, verbose, dry_run)
    result = app.manager.repo_remove(list(names))
    for name in result["removed"]:
        app.out.line(f"Removed repository {name!r}")
    app.out.result(result)


@command(repo, "list")
@click.pass_context
def repo_list(ctx, as_json, verbose, dry_run):
    """List registered repositories."""
    app = _app(ctx, as_json, verbose, dry_run)
    result = app.manager.repo_list()
    if result["repos"]:
        for entry in result["repos"]:
            app.out.line(f"{entry['name']}: {entry['path']}")
    else:
        app.out.line("no repositories registered")
    app.out.result(result)


# --------------------------------------------------------------------------
# pkg search
# --------------------------------------------------------------------------
@command(cli, "search")
@click.argument("query")
@click.option(
    "--repo",
    "repo_filters",
    multiple=True,
    metavar="NAME",
    help="Restrict the search to this repository (repeatable).",
)
@click.pass_context
def search(ctx, query, repo_filters, as_json, verbose, dry_run):
    """Search names and descriptions (case-insensitive substring)."""
    app = _app(ctx, as_json, verbose, dry_run)
    result = app.manager.search(query, repo_filters)
    if result["matches"]:
        for m in result["matches"]:
            app.out.line(
                f"{m['name']} {m['version']} - {m['description']} ({m['repo']})"
            )
    else:
        app.out.line(f"no packages match {query!r}")
    app.out.result(result)


# --------------------------------------------------------------------------
# pkg install
# --------------------------------------------------------------------------
@command(cli, "install")
@click.argument("names", nargs=-1, required=True)
@click.option(
    "--version",
    "version_spec",
    metavar="VERSION",
    help="Exact version to install (only valid with a single package).",
)
@click.pass_context
def install(ctx, names, version_spec, as_json, verbose, dry_run):
    """Install one or more packages, resolving required dependencies.

    Optional dependencies are reported but never installed.
    """
    app = _app(ctx, as_json, verbose, dry_run)
    if version_spec and len(names) > 1:
        raise click.UsageError(
            "--version cannot be combined with multiple package names"
        )
    result = app.manager.install(list(names), version_spec, app.out.dry_run)
    past = {"install": "Installed", "upgrade": "Upgraded", "downgrade": "Downgraded"}
    for entry in result["plan"]:
        if entry["action"] == "keep":
            app.out.line(f"{entry['name']} {entry['version']} is already installed")
        else:
            verb = entry["action"]
            suffix = "" if entry["previous"] is None else f" (was {entry['previous']})"
            if result["dry_run"]:
                app.out.line(f"Would {verb} {entry['name']} {entry['version']}{suffix}")
            else:
                app.out.line(f"{past[verb]} {entry['name']} {entry['version']}{suffix}")
    for entry in result["plan"]:
        for opt in entry["optional_dependencies"]:
            if not opt["satisfied"]:
                app.out.line(
                    f"optional dependency not installed: {opt['name']} {opt['specifier']}"
                )
    if result["changed"] == 0:
        app.out.line("nothing to do; all requested packages are installed")
    app.out.result(result)


# --------------------------------------------------------------------------
# pkg remove
# --------------------------------------------------------------------------
@command(cli, "remove")
@click.argument("names", nargs=-1, required=True)
@click.option(
    "--cascade",
    is_flag=True,
    help="Also remove installed packages that depend on the targets.",
)
@click.pass_context
def remove(ctx, names, cascade, as_json, verbose, dry_run):
    """Remove installed packages.

    Refuses to remove a package other installed packages depend on
    unless --cascade (or the auto_cascade config key) is set.
    """
    app = _app(ctx, as_json, verbose, dry_run)
    result = app.manager.remove(list(names), cascade, app.out.dry_run)
    prefix = "Would remove" if result["dry_run"] else "Removed"
    for name in result["removed"]:
        app.out.line(f"{prefix} {name}")
    app.out.result(result)


# --------------------------------------------------------------------------
# pkg update
# --------------------------------------------------------------------------
@command(cli, "update")
@click.argument("name", required=False)
@click.pass_context
def update(ctx, name, as_json, verbose, dry_run):
    """Update a package, or every installed package, to the newest version."""
    app = _app(ctx, as_json, verbose, dry_run)
    result = app.manager.update(name, app.out.dry_run)
    for entry in result["updated"]:
        verb = "Would update" if result["dry_run"] else "Updated"
        app.out.line(f"{verb} {entry['name']} {entry['from']} -> {entry['to']}")
    for name_ in result["up_to_date"]:
        app.out.line(f"{name_} is up to date")
    if not result["updated"] and not result["up_to_date"] and not result["unavailable"]:
        app.out.line("nothing to update")
    app.out.result(result)


# --------------------------------------------------------------------------
# pkg info
# --------------------------------------------------------------------------
@command(cli, "info")
@click.argument("name")
@click.pass_context
def info(ctx, name, as_json, verbose, dry_run):
    """Show metadata for an installed or available package."""
    app = _app(ctx, as_json, verbose, dry_run)
    result = app.manager.info(name)
    app.out.line(f"name: {result['name']}")
    app.out.line(f"version: {result['version']}")
    app.out.line(f"repo: {result['repo']}")
    if result["description"]:
        app.out.line(f"description: {result['description']}")
    app.out.line(f"installed: {'yes' if result['installed'] else 'no'}")
    if result["latest_available"] and result["latest_available"] != result["version"]:
        app.out.line(f"latest available: {result['latest_available']}")
    deps = [f"{d['name']} {d['specifier']}".strip() for d in result["dependencies"]]
    app.out.line(f"dependencies: {', '.join(deps) if deps else 'none'}")
    opts = [
        f"{d['name']} {d['specifier']}".strip()
        + (" (satisfied)" if d.get("satisfied") else " (not installed)")
        for d in result["optional_dependencies"]
    ]
    app.out.line(f"optional dependencies: {', '.join(opts) if opts else 'none'}")
    app.out.result(result)


# --------------------------------------------------------------------------
# pkg config
# --------------------------------------------------------------------------
@cli.group(no_args_is_help=True)
def config():
    """Read and write user configuration (keys: auto_cascade, default_repo)."""


@command(config, "get")
@click.argument("key")
@click.pass_context
def config_get(ctx, key, as_json, verbose, dry_run):
    """Print the value of a configuration key."""
    app = _app(ctx, as_json, verbose, dry_run)
    result = app.manager.config_get(key)
    value = result["value"]
    text = (
        "true"
        if value is True
        else "false" if value is False else "not set" if value is None else str(value)
    )
    app.out.line(f"{key} = {text}")
    app.out.result(result)


@command(config, "set")
@click.argument("key")
@click.argument("value")
@click.pass_context
def config_set(ctx, key, value, as_json, verbose, dry_run):
    """Set a configuration key to a value."""
    app = _app(ctx, as_json, verbose, dry_run)
    result = app.manager.config_set(key, value)
    text = (
        "true"
        if result["value"] is True
        else "false" if result["value"] is False else str(result["value"])
    )
    app.out.line(f"Set {result['key']} = {text}")
    app.out.result(result)


@command(config, "unset")
@click.argument("key")
@click.pass_context
def config_unset(ctx, key, as_json, verbose, dry_run):
    """Reset a configuration key to its default."""
    app = _app(ctx, as_json, verbose, dry_run)
    result = app.manager.config_unset(key)
    app.out.line(
        f"Unset {result['key']} (value was set)"
        if result["existed"]
        else f"{result['key']} was already unset"
    )
    app.out.result(result)


# --------------------------------------------------------------------------
# pkg doctor
# --------------------------------------------------------------------------
@command(cli, "doctor")
@click.option(
    "--fix",
    is_flag=True,
    help="Apply conservative fixes (never deletes installed state).",
)
@click.pass_context
def doctor(ctx, fix, as_json, verbose, dry_run):
    """Diagnose the data directory, config, repositories and installed state.

    --fix only creates the data directory, resets a malformed config
    file, and unregisters repositories whose path or metadata is gone.
    It never removes installed-package records.
    """
    app = _app(ctx, as_json, verbose, dry_run)
    result = app.manager.doctor(fix)
    for entry in result["issues"]:
        state = "fixed: " if entry["fixed"] else "issue: "
        app.out.line(f"{state}{entry['message']}")
    if result["healthy"]:
        app.out.line(
            "no problems detected"
            if not result["issues"]
            else "all detected problems were fixed"
        )
    app.out.result(result)
    if not result["healthy"]:
        ctx.exit(20)


def main() -> None:
    """Console entry point."""
    cli(prog_name="pkg")


if __name__ == "__main__":
    main()