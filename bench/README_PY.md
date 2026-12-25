# pkg

A local package-manager simulator. `pkg` manages a simulated world of
packages, repositories and installed state that lives entirely inside a
data directory you control. It never accesses the network, never runs
shell commands, and never writes outside that directory.

## Setup (uv)

```bash
uv sync                  # create .venv, install pkg + dev dependencies (editable)
uv run pytest            # run the test suite
uv run pkg --help        # run the CLI
```

The console entry point is `pkg` (`uv run pkg ...`, or `pkg` directly with
the venv activated).

## Commands

```
pkg repo add PATH... [--name NAME]   register local repositories (validated)
pkg repo remove NAME...              unregister repositories (files untouched)
pkg repo list                        list registered repositories (alias: ls)
pkg search QUERY [--repo NAME]...    substring search over names+descriptions
pkg install NAME... [--version V]    install packages + required dependencies
pkg remove NAME... [--cascade]       remove; refuses while dependents exist
pkg update [NAME]                    update one package or everything installed
pkg info NAME                        metadata for an installed or available package
pkg config get|set|unset KEY         manage configuration
pkg doctor [--fix]                   diagnose data dir, config, repos, state
```

Top-level aliases: `rm` = `remove`. In the `repo` group: `rm` = `remove`,
`ls` = `list`.

Global flags (accepted before **or** after the subcommand):

- `--json` - stdout carries exactly one valid JSON document; diagnostics
  go to stderr. Errors are also emitted as JSON:
  `{"error": {code, type, message, hint}}`.
- `--verbose` / `-v` - diagnostics (data dir, resolution decisions, writes) to stderr.
- `--dry-run` - preview the operation; never changes any file or state.

Additional conventions:

- No abbreviation matching. `pkg ins` or `--dry-runn` are rejected
  (exit 2) with a "Did you mean ...?" suggestion, never guessed.
- Multiple names/paths may be passed to `install`, `remove`,
  `repo add` and `repo remove`; `--repo` may be repeated on `search`.
- All output is deterministic: results are sorted by name; no
  timestamps or random identifiers are ever written.

## Data layout

Chosen by `--data-dir PATH`, else `$PKG_DATA_DIR`, else `~/.pkg`:

```
<data_dir>/
    config.json     user configuration (see below)
    repos.json      registered repositories, in registration order
    installed.json  simulated installed packages
```

A **repository** is any directory containing a `metadata.json`:

```json
{
	"packages": [
		{
			"name": "requests",
			"version": "2.31.0",
			"description": "HTTP library",
			"dependencies": [{ "name": "urllib3", "specifier": ">=1.21" }],
			"optional_dependencies": [{ "name": "socks", "specifier": ">=1.0" }]
		}
	]
}
```

All data is validated before use; malformed files produce clear errors
(and `pkg doctor` findings) instead of being acted on. All writes are
atomic (temp file + rename), so an interrupted run cannot corrupt state.
`installed.json` records `{"name": {version, repo, dependencies}}`.

## Configuration keys

| Key            | Type   | Default | Meaning                                           |
| -------------- | ------ | ------- | ------------------------------------------------- |
| `auto_cascade` | bool   | `false` | `pkg remove` behaves as if `--cascade` was given  |
| `default_repo` | string | unset   | restricts search/install/update to one repository |

Missing/empty config files yield safe defaults; malformed ones fail with
exit 13 and can be reset with `pkg doctor --fix`.

## Resolution rules

- Versions and constraints are PEP 440 (`packaging`); `""` means any version.
- Candidate versions are tried newest-first; repositories are searched in
  registration order (first registration of a (name, version) wins).
- An installed package satisfying all constraints is kept; one that does
  not is replaced by the newest satisfying version - upgrades _and_
  downgrades happen explicitly and are reported.
- The resolver is greedy without backtracking; conflicting requirements
  surface as a clear `version conflict` error.
- Optional dependencies are reported in the install plan but never installed.
- Dependency cycles are reported as errors (`a -> b -> a`), never traversed.

## Exit codes

| Code | Meaning                                                                     |
| ---- | --------------------------------------------------------------------------- |
| 0    | success                                                                     |
| 2    | usage error (Click): unknown command/option, missing or invalid args        |
| 10   | not found: unknown package or repository                                    |
| 11   | conflict: unsatisfiable constraints, dependency cycles, remove blocked      |
| 12   | a required dependency exists in no repository                               |
| 13   | configuration error: unknown key, invalid value, malformed config file      |
| 20   | operation failure: invalid data/values, malformed metadata, doctor findings |

## `pkg doctor`

Checks the data directory, config file, repository registry, each
repository's path/metadata, and the installed state (orphans, missing
dependencies). Exits 0 when healthy, 20 when issues remain. `--fix` is
conservative: it creates the data directory, resets a malformed config to
defaults, and unregisters repositories whose path or metadata has
disappeared. It **never** deletes or rewrites installed-package records
and never touches anything outside the data directory.

## Limitations (deliberate)

- Installation is simulated via `installed.json`; no real software is installed.
- No network access of any kind; repositories are local directories.
- Single-version-per-install model: installing a different version
  replaces the previous one (reported as `upgrade`/`downgrade`).
- The resolver is greedy (no backtracking), which is deterministic and
  fast but means the first selection wins when constraints conflict.