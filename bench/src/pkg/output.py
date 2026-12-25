"""Output handling: human mode vs strict JSON mode.

Guarantees:

- In JSON mode stdout receives exactly one valid JSON document and
  nothing else; diagnostics go to stderr.
- In human mode, results go to stdout; warnings, verbose diagnostics
  and errors go to stderr.
- Errors in JSON mode are also emitted as a JSON object on stdout.
"""

from __future__ import annotations

import json

import click

from .errors import PkgError


class Output:
    def __init__(self) -> None:
        self.json_mode = False
        self.verbose = False
        self.dry_run = False

    def set_flags(
        self,
        json_mode: bool | None = None,
        verbose: bool | None = None,
        dry_run: bool | None = None,
    ) -> None:
        """Merge command-level flags with group-level ones (logical OR)."""
        if json_mode:
            self.json_mode = True
        if verbose:
            self.verbose = True
        if dry_run:
            self.dry_run = True

    # ------------------------------------------------------------------ human
    def line(self, message: str) -> None:
        """Result line: stdout in human mode only."""
        if not self.json_mode:
            click.echo(message)

    def diag(self, message: str) -> None:
        """Verbose diagnostic: stderr, only with --verbose."""
        if self.verbose:
            click.echo(f"pkg: {message}", err=True)

    def warn(self, message: str) -> None:
        """Warning: always stderr (never stdout, so JSON stays clean)."""
        click.echo(f"pkg: warning: {message}", err=True)

    # ------------------------------------------------------------------- json
    def result(self, data: object) -> None:
        """Emit the structured result. JSON mode: one JSON document on stdout."""
        if self.json_mode:
            click.echo(json.dumps(data, indent=2, sort_keys=True, ensure_ascii=False))

    def error(self, exc: PkgError) -> None:
        if self.json_mode:
            click.echo(
                json.dumps(
                    {
                        "error": {
                            "code": exc.exit_code,
                            "type": exc.error_type,
                            "message": str(exc),
                            "hint": exc.hint,
                        }
                    },
                    indent=2,
                    sort_keys=True,
                    ensure_ascii=False,
                )
            )
        else:
            click.echo(f"pkg: error: {exc}", err=True)
            if exc.hint:
                click.echo(f"pkg: hint: {exc.hint}", err=True)