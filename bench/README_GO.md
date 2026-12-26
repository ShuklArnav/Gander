# pkg — a local package-manager simulator (Go)

`pkg` is a self-contained package-manager simulator written in Go on top of
[Cobra](https://github.com/spf13/cobra). It implements **SPEC.md v1.0** and
manages simulated repositories, package indexes, an installed-package set
and configuration — all stored as JSON under a single data directory.

**Safety guarantees:** `pkg` never performs network requests, never runs
shell commands, and never reads or writes anything outside its data
directory (and the repository directories you explicitly register, which
it only reads).

## Build, test, run

```sh
cd pkg-go
go mod tidy                 # fetch dependencies (build time only)
go build -o pkg .           # produces pkg.exe on Windows
go vet ./...
go test ./...               # unit + integration tests, no network needed
```

Run it:

```sh
./pkg --help
./pkg repo add /path/to/a-repository          # registers basename "a-repository"
./pkg --data-dir <dir> install beta
```

The data directory is resolved as (SPEC Section 3): `--data-dir` →
`$PKG_DATA_DIR` → `$HOME/.pkg` (Windows: `%USERPROFILE%\.pkg`). Tests
always pass `--data-dir` pointing at a temporary directory.

## Commands

| Command | Aliases | Description |
| --- | --- | --- |
| `pkg repo add <PATH>... [--name NAME]` | `repositories` (group) | Register repositories. The name defaults to the directory basename; `--name` works with a single path only. All repositories are validated before any is registered. |
| `pkg repo remove <NAME>...` | `repo rm` | Unregister repositories, all-or-nothing. Directories are never touched. |
| `pkg repo list` | `repo ls` | One line per repository, sorted by name: `<name>: <path>`. |
| `pkg search <QUERY> [--repo NAME]...` | `find` | Case-insensitive substring match on name + description. Sorted by name, then version newest first. |
| `pkg install <NAME>... [--version VER]` | `add`, `i` | Resolve and install; `--version` pins one package exactly. |
| `pkg remove <NAME>... [--cascade]` | `rm`, `uninstall` | Uninstall; `--cascade` also removes installed dependents. The `auto_cascade` config key implies `--cascade`. |
| `pkg update [<NAME>...]` | `up` | Upgrade installed packages to the newest version satisfying their dependents. Never downgrades. |
| `pkg info <NAME>` | `show` | Show installed or newest-available metadata. |
| `pkg config get/set/unset <KEY>` | — | Manage configuration; keys match `^[a-z][a-z0-9_-]*$`, unknown keys round-trip. |
| `pkg doctor [--fix]` | `health` | Diagnose the data directory; `--fix` applies conservative repairs. |

Global flags (SPEC 7.1), usable before or after the subcommand:
`--data-dir`, `--json`, `-v/--verbose`, `--dry-run`, `-h/--help`,
`-V/--version`.

Behavior notes:

- **Abbreviations are disabled**: `pkg ins` and `--vers` are errors (exit 2)
  with a "Did you mean: …?" suggestion.
- `--dry-run` prefixes actions with "Would ", writes nothing, and sets
  `"dry_run": true` in JSON mode.
- `--json` emits exactly one pretty-printed JSON object (2-space indent) on
  stdout; diagnostics go to stderr. On errors stdout carries
  `{"error": {"code", "type", "message", "hint"}}` (SPEC 9.3).
- `--verbose` writes `[verbose] …` diagnostics to stderr.
- All-or-nothing semantics: repo add/remove, install, remove, update either
  fully apply or change nothing (single atomic state write).

## Exit codes (SPEC Section 8)

| Code | Meaning |
| --- | --- |
| 0 | Success (including "nothing to do" and doctor warnings) |
| 2 | Usage error: unknown command/flag, wrong argument count, invalid names |
| 3 | Not found: unknown package, repository, or pinned target |
| 10 | Conflict: unsatisfiable constraints, dependency cycles, remove blocked, "no compatible version available" on update |
| 11 | Version conflict during install (includes breaking installed dependents) |
| 12 | Missing dependency: a required dependency is not available in any repository |
| 13 | Config error: malformed config.json, invalid key/value |
| 20 | Operation failure: malformed state files, I/O errors, doctor findings |

## Data layout (SPEC Sections 3-4)

```
<data-dir>/
  repositories.json   {"repositories": {"name": "/absolute/path", ...}}
  installed.json      {"packages": {"name": {"version", "repo",
                        "dependencies", "optional-dependencies"}, ...}}
  config.json         {"auto_cascade": "true", "default_repo": "main", ...}
<repo-path>/
  index.json          {"packages": [{"name", "version", "description",
                        "dependencies", "optional-dependencies"}, ...]}
```

- Missing or **empty** files are safe defaults; malformed files are errors
  (config → 13, others → 20) that `pkg doctor --fix` can repair.
- All writes are atomic (temp file + fsync + rename) with mode 0644 files
  and 0755 directories; stored paths are absolute with forward slashes.
- `optional_dependencies` is accepted as an alias of
  `optional-dependencies` when reading indexes.

## Versions and constraints (SPEC Section 2)

- Versions are strict SemVer 2.0.0 (`MAJOR.MINOR.PATCH[-prerelease][+build]`,
  no `v` prefix), parsed with `blang/semver`.
- Constraints: `*`/empty (any), `=`, `==`, `!=`, `>=`, `<=`, `>`, `<`, and
  compound forms like `>=1.0.0,<2.0.0` (all parts must hold). The caret
  form `^X.Y.Z` is also accepted (the spec's own examples use it).
- Pre-releases sort below their release; `>=1.0.0` does **not** match
  `1.0.0-alpha`, while `>=1.0.0-alpha` matches `1.0.0`. A bare `*`
  constraint matches pre-releases.

## Resolution (SPEC Section 10)

- Greedy, newest-first, no backtracking: repositories are searched in
  sorted name order; for each package the **newest** version satisfying all
  accumulated constraints is selected. A later constraint that conflicts
  with an earlier selection is a hard error (exit 11 during install).
- Constraints accumulate from the request, `--version`, and **every
  installed package**, so installs and updates never silently break the
  installed set (SPEC 10.3).
- Already-installed packages at a satisfying version are kept
  (`<name> <version> is already installed`); use `pkg update` to upgrade.
- Optional dependencies are reported (with satisfaction status) but never
  installed automatically.
- Cycles, missing dependencies and conflicts are hard errors; traversal is
  sorted so messages are deterministic.

## Configuration

| Key | Type | Effect |
| --- | --- | --- |
| `auto_cascade` | `"true"`/`"false"` | `remove` behaves as if `--cascade` was given. |
| `default_repo` | string | Restricts search/install/update to this repository when `--repo` is absent. |

Unknown keys are preserved on write.

## Doctor

Checks in order: data directory, state files valid JSON, config validity,
repository directories + index.json, package manifests, installed-package
repository references, installed-state cycles, installed dependencies
present. Output is `issue: …` / `fixed: …` lines, then `no problems
detected` or `all detected problems were fixed`; exit 20 when issues
remain.

`--fix` creates the missing data directory, resets a malformed config.json
to `{}`, and unregisters repositories whose directory or index.json is
missing or invalid. It never modifies `installed.json`, never rewrites a
malformed `repositories.json` (reported only), and never deletes anything
outside the data directory.

## Testing

`go test ./...` covers, per package:

- **version**: SemVer parsing, prerelease ordering, the full constraint
  grammar and the prerelease exclusion rules.
- **resolver**: chains, keeps, upgrades, conflicts, no-backtracking hard
  errors, cycles, seed protection, optional-dependency reporting,
  prerelease selection, determinism.
- **store**: atomic writes, empty/missing/malformed handling, data-dir
  precedence.
- **app**: repo lifecycle and atomicity, install/keep/upgrade/downgrade,
  cascade + auto_cascade, update semantics, search, info, config variants,
  malformed state handling, doctor repairs.
- **cli** (integration against the compiled binary, temp-dir isolation):
  help/version, suggestions and abbreviation rejection, all aliases,
  spec output formats, exit codes 0/2/3/10/11/12/13/20, JSON validity and
  stdout purity, JSON error objects, verbose diagnostics, dry-run
  byte-identical state, Unicode names, paths with spaces, `default_repo`
  scoping, and cross-run output determinism.

No test needs network access; the binary itself never makes network calls.

## Deliberate interpretation notes

- SPEC 6.6 says a blocked remove exits 11, but the Section 8 table assigns
  "remove blocked" to 10; this implementation follows the table (10).
- A malformed `repositories.json` is reported by `doctor` but not
  auto-repaired, since Section 6.10's `--fix` list sanctions unregistering
  entries only.
- `info` prints dependency names (sorted) and optional dependencies as
  `name (installed|not installed)`; the spec leaves the exact list content
  open.
- "nothing to update" prints when nothing was updated and no up-to-date
  lines apply; per-target `<name> is up to date` lines are printed
  otherwise.
