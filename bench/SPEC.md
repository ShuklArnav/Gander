# pkg Specification v1.0
**A unified specification for all pkg implementations (Python, Rust, Go, etc.)**
This document defines the complete, implementation-agnostic specification for `pkg`, a local package-manager simulator. All implementations MUST conform to this specification to ensure functional equivalence for benchmarking.
---
## Table of Contents
1. [Overview](#1-overview)
2. [Version Specification](#2-version-specification)
3. [Data Directory Layout](#3-data-directory-layout)
4. [File Formats](#4-file-formats)
   - [Repository Index](#41-repository-index-indexjson)
   - [Repository Registry](#42-repository-registry-repositoriesjson)
   - [Installed State](#43-installed-state-installedjson)
   - [Configuration](#44-configuration-configjson)
5. [Validation Rules](#5-validation-rules)
6. [Commands](#6-commands)
7. [Command-Line Interface](#7-command-line-interface)
8. [Exit Codes](#8-exit-codes)
9. [Error Handling](#9-error-handling)
10. [Resolution Algorithm](#10-resolution-algorithm)
11. [Output Format](#11-output-format)
12. [Deterministic Behavior](#12-deterministic-behavior)
13. [Implementation Notes](#13-implementation-notes)
---
## 1. Overview
`pkg` is a local package-manager simulator that:
- Manages a simulated world of packages, repositories, and installed state
- Never accesses the network
- Never runs shell commands
- Never writes outside its data directory
- Produces deterministic, reproducible results
All data is stored beneath a **data directory** in JSON files. All writes are atomic (temp file + sync + rename) to prevent corruption from interrupted operations.
---
## 2. Version Specification
### 2.1 Version Format
Versions MUST conform to **Semantic Versioning 2.0.0**, including its rules forbidding leading zeroes in numeric version and prerelease identifiers. Version strings are ASCII-only and at most 256 characters (Section 5.2).

**Examples**: `1.0.0`, `1.2.3-alpha`, `2.0.0-beta.1+build.123`
### 2.2 Version Constraints
Constraints use the following pkg-specific grammar, drawing on PEP 440 and semver spellings. The matching rules below are normative for `pkg`:
```
constraint = "*" / "" / simple / compound
simple     = operator version
compound   = simple (separator simple)*
separator  = [whitespace] "," [whitespace]
operator   = "=" / "==" / "!=" / ">=" / "<=" / ">" / "<"
whitespace = (" " / "\t")+
```
`*` and the empty string each stand alone and mean any version, including prereleases. Compound constraints use commas; whitespace is allowed only around commas. The caret operator `^` is **not** part of this specification.

**Semantics**:
- `=1.2.3` or `==1.2.3` = exactly version 1.2.3
- `!=1.2.3` = any version except 1.2.3
- `>=1.2.3` = version 1.2.3 or higher
- `<=1.2.3` = version 1.2.3 or lower
- `>1.2.3` = any version strictly higher than 1.2.3
- `<1.2.3` = any version strictly lower than 1.2.3
- `>=1.0.0,<2.0.0` = version 1.x (compatible with 1.0.0)

**Compound constraints**: All comparators are combined with AND. A version must satisfy every comparator; there is no left-to-right override.

**Pre-release versions and build metadata**:
- SemVer precedence is used: `1.0.0-alpha < 1.0.0-beta < 1.0.0`.
- Build metadata does not affect precedence or constraint matching.
- For ordering operators (`>`, `>=`, `<`, `<=`), a prerelease candidate is eligible only when the comparator's version also contains a prerelease identifier. Thus `>=1.0.0` and `<1.0.0` do NOT match `1.0.0-alpha`, while `>=1.0.0-alpha` DOES match `1.0.0`.
- Exact and inequality operators use ordinary SemVer equality; `*` and the empty constraint match prereleases.
**Note**: Implementations MUST use a version comparison library that supports Semantic Versioning 2.0.0. Recommended libraries:
- Python: `semver` package (NOT `packaging`)
- Rust: `semver` crate
- Go: `blang/semver` package
---
## 3. Data Directory Layout
The data directory location is determined by the following precedence (first match wins):
1. `--data-dir <PATH>` command-line flag
2. `$PKG_DATA_DIR` environment variable
3. Platform default:
   - Windows: `%USERPROFILE%\.pkg`
   - Unix: `$HOME/.pkg`
**Directory structure**:
```
<data_dir>/
├── repositories.json   # Registered repositories
├── installed.json      # Installed packages
└── config.json         # User configuration
```
All files are optional. Missing or empty files are treated as empty/unspecified (safe defaults).
---
## 4. File Formats
All state files MUST be valid UTF-8 encoded JSON with the following structure:
### 4.1 Repository Index (`index.json`)
Each repository is a directory containing an `index.json` file:
```json
{
  "packages": [
    {
      "name": "toolkit",
      "version": "1.2.3",
      "description": "Human-readable description",
      "dependencies": {
        "base": ">=1.0.0,<2.0.0",
        "libc": ">=1.0.0"
      },
      "optional-dependencies": {
        "extra": ">=1.0.0"
      }
    }
  ]
}
```
**Fields**:
- `packages` (required): Array of package objects
  - `name` (required): Package name, validated per Section 5.1
  - `version` (required): Package version string, validated per Section 2.1
  - `description` (optional): Human-readable description, string, default `""`
  - `dependencies` (optional): Object mapping dependency name to version constraint string, default `{}`
  - `optional-dependencies` (optional): Object mapping optional dependency name to version constraint string, default `{}`
**Validation**: All packages in the index MUST be validated per Section 5. All dependency names MUST be valid package names. All version constraints MUST be valid per Section 2.2.
**Note**: The hyphenated form `optional-dependencies` is the canonical field name. Implementations MAY also accept `optional_dependencies` for compatibility.
### 4.2 Repository Registry (`repositories.json`)
```json
{
  "repositories": {
    "main": "/absolute/path/to/main",
    "extra": "/absolute/path/to/extra"
  }
}
```
**Fields**:
- `repositories` (required): Object mapping repository name to absolute filesystem path
  - Keys: Repository name, validated per Section 5.1
  - Values: Absolute path string, stored with forward slashes (`/`) on all platforms
**Ordering**: Repository registration order is NOT preserved in this format. Implementations MUST use **sorted name order** when processing repositories (sorted by repository name, ascending).
**Validation**: All repository names MUST be valid per Section 5.1. All paths MUST be absolute. A registered path may be stale (its directory or index is missing or invalid); this is a `pkg doctor` finding rather than a JSON schema error. `repo add` requires a valid existing repository.
### 4.3 Installed State (`installed.json`)
```json
{
  "packages": {
    "toolkit": {
      "version": "1.2.3",
      "repo": "main",
      "dependencies": {
        "base": ">=1.0.0,<2.0.0",
        "libc": ">=1.0.0"
      },
      "optional-dependencies": {
        "extra": ">=1.0.0"
      }
    }
  }
}
```
**Fields**:
- `packages` (required): Object mapping installed package name to its state
  - `version` (required): Installed version string
  - `repo` (required): Name of the repository from which this package was installed. It MUST be a valid repository name, but it need not still be registered; see Sections 6.2 and 6.10.
  - `dependencies` (required): Object mapping dependency name to the version constraint that was in effect when this package was installed. MUST match the manifest dependencies at install time, not necessarily a later changed manifest.
  - `optional-dependencies` (required): Object mapping optional dependency name to its version constraint. May be empty `{}`.
**Validation**: All package names and repository names MUST be valid per Section 5.1. All version constraints MUST be valid per Section 2.2. A repository reference that is no longer registered remains structurally valid but is reported by `pkg doctor`.
### 4.4 Configuration (`config.json`)
```json
{
  "auto_cascade": "true",
  "default_repo": "main"
}
```
**Fields**: All fields are optional. Unknown fields with valid keys MUST be preserved (round-trip safe).
**Defined keys**:
- `auto_cascade` (boolean as string): If `"true"`, `remove` behaves as if `--cascade` was given. Default behavior when absent: `"false"`.
- `default_repo` (string): If set, restricts search/install/update to this repository only. Default: not set (all repositories)
**Validation**:
- Config keys MUST match `^[a-z][a-z0-9_-]*$` (lowercase alphanumeric, hyphens, underscores)
- Config values MUST be strings
- When present, `auto_cascade` MUST be stored as exactly `"true"` or `"false"`. `config set` accepts those values case-insensitively and stores the canonical lowercase form; other values are configuration errors.
- `default_repo`, when nonempty, MUST be a valid repository name. If it is not registered, search/install/update fail with not found.
- Unknown keys MAY contain arbitrary strings and MUST be preserved.

**Defaults versus stored values**: Defaults describe behavior, not synthesized stored values. `config get` reports `"not set"` for an absent key, including `auto_cascade`; `remove` treats an absent `auto_cascade` as `"false"`.
---
## 5. Validation Rules
### 5.1 Package and Repository Names
Names MUST satisfy all of the following:
1. **Length**: 1 to 128 characters (inclusive)
2. **First character**: Unicode letter (`\p{L}`) or Unicode number (`\p{N}`)
3. **Subsequent characters**: Unicode letter, Unicode number, or one of: `.` (period), `-` (hyphen), `_` (underscore)
4. **Reserved names**: The following names are reserved and MUST NOT be used: `""`, `"."`, `".."`, `"pkg"`, `"root"`, `"admin"`
**Regex** (informative, not normative):
```
^[\p{L}\p{N}][\p{L}\p{N}._-]{0,127}$
```
### 5.2 Version Strings
Version strings MUST:
1. Conform to Semantic Versioning 2.0.0 as defined in Section 2.1
2. Contain only ASCII characters (for simplicity in benchmarking)
3. Not exceed 256 characters
### 5.3 Version Constraints
Constraint strings MUST:
1. Conform to the grammar in Section 2.2
2. Not exceed 512 characters
3. Use valid operator syntax
### 5.4 Config Keys
Config keys MUST match: `^[a-z][a-z0-9_-]*$`
---
## 6. Commands
### 6.1 `repo add <PATH>... [--name NAME]`
Register one or more local repositories.
**Arguments**:
- `PATH` (required, positional, repeatable): Absolute or relative path to a directory containing `index.json`. If relative, resolved against the current working directory.
- `--name NAME` (optional): Explicit repository name. If not provided, the directory's basename is used.
**Behavior**:
- Validate that the directory exists
- Validate that `index.json` exists and is valid
- Validate that the repository name is unique (not already registered)
- If multiple paths are given, `--name` cannot be used (error)
- Repository names are case-sensitive
**Atomicity**: All repositories are validated before any are added. If any validation fails, none are added.
### 6.2 `repo remove <NAME>...` (alias: `rm`)
Unregister repositories by name.
**Arguments**:
- `NAME` (required, positional, repeatable): Repository names to remove
**Behavior**:
- All named repositories must exist, or the command fails with no changes
- Removing a repository does NOT delete any files on disk
- Installed packages from removed repositories remain installed but cannot be updated
**Atomicity**: All-or-nothing. If any name is invalid, none are removed.
### 6.3 `repo list` (alias: `ls`)
List all registered repositories.
**Behavior**:
- Output: One line per repository, sorted by repository name
- Format: `<name>: <path>`
### 6.4 `search <QUERY> [--repo NAME]...` (alias: `find`)
Search for packages by name or description.
**Arguments**:
- `QUERY` (required, positional): Case-insensitive substring to search for
- `--repo NAME` (optional, repeatable): Restrict search to specific repositories. If not provided, search all registered repositories.
**Behavior**:
- Search both package names and descriptions
- Match is case-insensitive substring match, independently against the name and description; do not concatenate them
- If `--repo` is provided, only search the specified repositories
- If no repositories are registered, return no matches (not an error), unless `default_repo` names an unregistered repository as described in Section 4.4
- Results are sorted by package name, then by version (newest first)
**Output**:
- One line per matching package: `<name> <version> - <description> (<repo>)`
- If no matches: output "no packages match '<query>'"
### 6.5 `install <NAME>... [--version VERSION]` (aliases: `add`, `i`)
Install one or more packages, resolving and installing required dependencies.
**Arguments**:
- `NAME` (required, positional, repeatable): Package names to install
- `--version VERSION` (optional): Pin to an exact version. Only valid when installing a single package. This option is local to `install`; it is not the global pkg-version flag. Use `-V` before a subcommand for the pkg version.

The install option `--version` is context-sensitive: it is valid only after the `install` subcommand. Before a subcommand, `--version` shows the pkg version as described in Section 7.1.
**Behavior**:
- Resolve all dependencies greedily (no backtracking)
- Install required dependencies automatically
- Optional dependencies are reported but NEVER installed automatically
- If the package is already installed and satisfies all constraints, keep it (action: "keep")
- If the installed version does not satisfy constraints, replace it (action: "upgrade" or "downgrade")
- Verify that the operation does not break any installed package (see Section 10.3)
- All installs are atomic: either all succeed or none are written
**Atomicity**: All-or-nothing. Either all packages and their dependencies are installed, or no state changes occur.
**Output**:
- For each package in the plan (sorted by name):
  - `install`: "Installed <name> <version> (from <repo>)"
  - `upgrade`: "Upgraded <name> <from> -> <to> (from <repo>)"
  - `downgrade`: "Downgraded <name> <from> -> <to> (from <repo>)"
  - `keep`: "<name> <version> is already installed"
- For each unsatisfied optional dependency: "optional dependency not installed: <name> <constraint>"
- If no changes: "nothing to do; all requested packages are installed"
### 6.6 `remove <NAME>... [--cascade]` (alias: `rm`, `uninstall`)
Remove installed packages.
**Arguments**:
- `NAME` (required, positional, repeatable): Package names to remove
- `--cascade` (optional): Also remove packages that depend on the targets
**Behavior**:
- If `auto_cascade` config is `"true"`, behave as if `--cascade` was given
- Check if any installed package depends on the targets
- If `--cascade` is NOT given and there are dependents, fail with exit code 10 (conflict)
- If `--cascade` IS given, remove dependents first (depth-first, sorted by name)
- All removals are atomic
**Output**:
- For each removed package: "Removed <name>"
### 6.7 `update [NAME]...` (alias: `up`)
Update installed packages to their newest available versions.
**Arguments**:
- `NAME` (optional, positional, repeatable): Specific packages to update. If not provided, update all installed packages.
**Behavior**:
- For each package (or all installed packages):
  - If the package is not offered by any selected repository, report "no compatible version available" and fail.
  - Otherwise, find the newest version that satisfies all constraints from installed dependents.
  - If a newer version exists and satisfies all constraints, upgrade it.
  - If no newer version exists and the installed version satisfies those constraints, report "up to date".
  - If versions exist but none satisfies those constraints, report "no compatible version available" and fail.
- Verify that the operation does not break any installed package (see Section 10.3)
- All updates are atomic
**Output**:
- For each updated package: "Updated <name> <from> -> <to>"
- For each up-to-date package: "<name> is up to date"
- If there are no updated packages and no up-to-date packages to report: "nothing to update"
### 6.8 `info <NAME>` (alias: `show`)
Show metadata for a package (installed or available).
**Arguments**:
- `NAME` (required, positional): Package name
**Behavior**:
- If the package is installed, show installed version
- Otherwise, show the newest available version
- If not found in any repository and not installed, error
**Output**:
```
name: <name>
version: <version>
repo: <repo>
description: <description>
installed: yes|no
[latest available: <version>]  # Only if different from shown version
dependencies: <comma-separated list> | none
optional dependencies: <comma-separated list with status> | none
```
### 6.9 `config get|set|unset <KEY> [VALUE]`
Manage configuration.
**Subcommands**:
`config get <KEY>`: Print the value of a configuration key.
- Output: `<key> = <value>` where value is:
  - `"true"` or `"false"` for boolean strings
  - The string value for other values
  - `"not set"` if the key does not exist
`config set <KEY> <VALUE>`: Set a configuration key.
- Output: "Set <key> = <value>"
- Validate the key per Section 5.4 and defined values per Section 4.4
`config unset <KEY>`: Remove a configuration key.
- Output: "Unset <key>" if the key existed, or "<key> was already unset" if it didn't

For an absent key, `config get` prints `not set` and `config unset` prints the already-unset message; both exit 0. They do not use exit code 3.
### 6.10 `doctor [--fix]` (alias: `health`)
Diagnose the data directory, configuration, repositories, and installed state.
**Arguments**:
- `--fix` (optional): Apply conservative fixes
**Checks** (in order):
1. Data directory exists
2. All data-directory state files are valid JSON (or missing/empty)
3. `config.json` contains valid configuration
4. `repositories.json` references existing directories with valid `index.json`
5. All package manifests in all repositories are valid
6. All installed packages reference valid repositories
7. No dependency cycles in installed state
8. All required installed dependencies are themselves installed and satisfy their recorded constraints
**--fix behavior**:
- Create the data directory if it doesn't exist
- Reset a `config.json` that is not valid JSON to `{}`; a well-formed but semantically invalid config remains an issue
- Unregister repositories whose directory or `index.json` is missing/invalid
- Does NOT delete or modify `installed.json`
- Does NOT delete any files outside the data directory
**Output**:
- For each issue: "issue: <description>" or "fixed: <description>" if fixed
- If healthy: "no problems detected" or "all detected problems were fixed" (if --fix)
**Exit code**: 0 if healthy after checks/fixes, 20 if issues remain
---
## 7. Command-Line Interface
### 7.1 Global Flags
All global flags can be placed **before** or **after** the subcommand, except the pkg-version flags. The pkg-version flags (`--version` and `-V`) are accepted only before a subcommand and show the pkg version. After `install`, `--version VERSION` is the local pin option defined in Section 6.5; `-V` is not an install pin.
| Flag | Short | Description |
|------|-------|-------------|
| `--data-dir <PATH>` | - | Override data directory |
| `--json` | - | Output JSON to stdout, diagnostics to stderr |
| `--verbose` | `-v` | Print diagnostics to stderr |
| `--dry-run` | - | Preview operation, no state changes |
| `--help` | `-h` | Show help |
| `--version` | `-V` | Show pkg version before a subcommand; see the exception above |
### 7.2 Abbreviation Matching
Abbreviation matching is **disabled**. Commands and options must be specified in full.
If an unknown command or option is given and a similar valid one exists, suggest it:
- "Did you mean: <suggestion>?"
- Only suggest if the edit distance is small (implementation-defined)
### 7.3 Command Aliases
| Command | Aliases |
|---------|---------|
| `repo` | `repositories` |
| `repo remove` | `repo rm` |
| `repo list` | `repo ls` |
| `remove` | `rm`, `uninstall` |
| `search` | `find` |
| `install` | `add`, `i` |
| `update` | `up` |
| `info` | `show` |
| `doctor` | `health` |
### 7.4 Help Text
- All commands and options MUST have help text
- Help text MUST be deterministic (no timestamps, random values)
- Global help MUST list all commands with their aliases
---
## 8. Exit Codes
| Code | Name | Description |
|------|------|-------------|
| 0 | Success | Command completed successfully |
| 2 | Usage Error | Invalid command/option/argument, bad CLI usage |
| 3 | Not Found | Package or repository not found |
| 10 | Conflict | Unsatisfiable constraints, dependency cycles, remove blocked |
| 11 | Conflict (Install) | Version conflict during install |
| 12 | Missing Dependency | Required dependency not available in any repository |
| 13 | Config Error | Invalid configuration key/value or malformed config file |
| 20 | Operation Failure | Malformed data, I/O errors, doctor findings |
**Error precedence**: When multiple errors could apply, use the most specific exit code.
---
## 9. Error Handling
### 9.1 Error Types
All errors MUST be one of the following types:
| Type | Exit Code | Description |
|------|-----------|-------------|
| `usage` | 2 | CLI usage error |
| `not_found` | 3 | Resource not found |
| `conflict` | 10, 11 | Version/constraint conflict |
| `missing_dependency` | 12 | Dependency not available |
| `config_error` | 13 | Configuration error |
| `operation_failure` | 20 | Other failures |
### 9.2 Error Messages
Error messages MUST:
1. Be human-readable and descriptive
2. Identify the specific problem
3. Suggest a solution if possible (via `hint` field)
4. Be deterministic (same error produces same message)
### 9.3 JSON Error Format
When `--json` is used and an error occurs, stdout MUST contain exactly one JSON object:
```json
{
  "error": {
    "code": 3,
    "type": "not_found",
    "message": "package 'alpha' was not found in any repository",
    "hint": "add a repository that provides 'alpha', then re-run the install"
  }
}
```
**Fields**:
- `code` (required): Exit code (integer)
- `type` (required): Error type (string, lowercase with underscores)
- `message` (required): Human-readable error message
- `hint` (optional): Suggestion for resolving the error

The `type` value MUST be exactly one of the types in Section 9.1; command-specific labels are not additional JSON error types.

The unhealthy `doctor` report defined in Section 6.10 is an exception: it emits its diagnostic JSON document and exits 20 without an error object.
---
## 10. Resolution Algorithm
### 10.1 Core Principles
- **Greedy**: Select the first valid candidate, no backtracking
- **Newest-first**: Try versions in descending order
- **First-encounter**: Repositories are searched in sorted name order
- **No backtracking**: A constraint that conflicts with an earlier selection is a hard error
### 10.2 Resolution Process
1. Collect all root requirements (command-line packages)
2. For each requirement, traverse its dependency tree:
   a. For a package with constraints, find all candidates from all repositories
   b. Filter candidates by all accumulated constraints
   c. Select the newest version satisfying all accumulated constraints, using the version ordering in Section 12. If the same (name, version) is offered by multiple repositories, use the repository whose name is lexicographically smallest.
   d. If no candidates exist, fail with `not_found` for a root request or `missing_dependency` for a dependency. If candidates exist but none satisfies all constraints, fail with `conflict` (a version-conflict error)
   e. Recursively resolve the selected package's dependencies
3. Detect cycles: If a package appears in the current resolution path, fail with `conflict` (a dependency-cycle error)
### 10.3 Verification Against Installed State
After resolution, before writing any state:
1. For each package being upgraded/downgraded/removed (the "changed" set):
2. For each installed package NOT in the changed set:
   a. Check if any of its dependencies are in the changed set
   b. If so, verify that the new version of the dependency satisfies the installed package's constraints
   c. If any constraint is violated, fail with `conflict`
This ensures that updates/removals don't break existing installations.
### 10.4 Optional Dependencies
- Optional dependencies are recorded in the manifest
- They are NEVER installed automatically
- They are reported in the install plan
- Their satisfaction status is tracked (satisfied if an installed package matches the constraint)
---
## 11. Output Format
### 11.1 Human-Readable Output
- All output to stdout (except errors, which go to stderr)
- Lines are newline-separated (`\n`)
- No trailing newline on the last line is acceptable
- Output MUST be deterministic and sorted where applicable
### 11.2 JSON Output
When `--json` is specified:
- stdout MUST contain exactly one valid JSON document
- The document MUST be a JSON object (not an array)
- Diagnostics (verbose output) MUST go to stderr
- The JSON MUST be pretty-printed with 2-space indentation
**Example JSON output structure**:
```json
{
  "success": true,
  "repositories": [
    {"name": "main", "path": "/path/to/main"}
  ],
  "packages": []
}
```
### 11.3 Verbose Output
When `--verbose` is specified:
- Diagnostic messages are printed to stderr
- Format: `[verbose] <message>`
- Diagnostics MUST include: data directory path, resolution decisions, file writes
- Diagnostics MUST go to stderr. When `--json` is used without `--verbose`, no diagnostics are printed.
### 11.4 Dry-Run Output
When `--dry-run` is specified:
- Prefix action messages with "Would " (e.g., "Would install alpha 1.0.0")
- No state is changed
- The `--json` output MUST include `"dry_run": true`
---
## 12. Deterministic Behavior
All operations MUST be deterministic:
1. **Sorting**: Output lists MUST be sorted consistently:
   - Package names: ascending lexicographic order
   - Versions: descending semantic version order (newest first); versions with equal precedence are ordered by raw version string ascending as a deterministic tie-breaker
   - Repository names: ascending lexicographic order
   - Config keys: ascending lexicographic order
2. **No randomness**: No random numbers, UUIDs, or timestamps in output
3. **Consistent hashing**: If hashing is needed, use a deterministic algorithm with a fixed seed
4. **Filesystem order**: When enumerating directories, use sorted order (not filesystem order)
---
## 13. Implementation Notes
### 13.1 Recommended Libraries
| Language | Version Parsing | CLI Parsing | JSON |
|----------|-----------------|-------------|------|
| Python | `semver` (PyPI) | `click` | `json` (stdlib) |
| Rust | `semver` crate | `clap` | `serde_json` |
| Go | `blang/semver` | `spf13/cobra` | `encoding/json` (stdlib) |
**Note**: Do NOT use `packaging` for Python (PEP 440) as it implements a different version scheme. Use `semver` package instead.
### 13.2 Atomic Writes
All state file writes MUST be atomic:
1. Write to a temporary file in the same directory
2. Sync the file to disk (`fsync` or equivalent)
3. Rename the temporary file to the target file
This ensures that an interrupted write does not corrupt state.
**Temporary file naming**:
- Format: `.<target_name>.tmp.<random>` or `.pkg-<target_name>.tmp`
- Must be in the same directory as the target file
- Must be cleaned up on failure
### 13.3 File Permissions
- All files MUST be created with mode `0644` (readable by all, writable by owner)
- All directories MUST be created with mode `0755`
### 13.4 Path Handling
- All stored paths MUST be absolute
- Relative paths from CLI MUST be resolved against the current working directory
- Stored paths and paths printed by `pkg` commands MUST use forward slashes (`/`) on all platforms. Platform-native separators MAY appear only in operating-system diagnostics.
### 13.5 Unicode Handling
- All text MUST be UTF-8 encoded
- Package names and descriptions MAY contain Unicode
- Paths MAY contain Unicode (implementation-dependent on platform)
### 13.6 Line Endings
- All text files (JSON, config) MUST use Unix line endings (`\n`)
- This applies even on Windows
---
## Appendix A: JSON Schemas
### A.1 Repository Index Schema
```json
{
  "$schema": "http://json-schema.org/draft-07/schema#",
  "type": "object",
  "properties": {
    "packages": {
      "type": "array",
      "items": {
        "$ref": "#/definitions/package"
      }
    }
  },
  "required": ["packages"],
  "definitions": {
    "package": {
      "type": "object",
      "properties": {
        "name": {"type": "string"},
        "version": {"type": "string"},
        "description": {"type": "string"},
        "dependencies": {
          "type": "object",
          "additionalProperties": {"type": "string"}
        },
        "optional-dependencies": {
          "type": "object",
          "additionalProperties": {"type": "string"}
        }
      },
      "required": ["name", "version"]
    }
  }
}
```
### A.2 Repository Registry Schema
```json
{
  "$schema": "http://json-schema.org/draft-07/schema#",
  "type": "object",
  "properties": {
    "repositories": {
      "type": "object",
      "additionalProperties": {"type": "string"}
    }
  },
  "required": ["repositories"]
}
```
### A.3 Installed State Schema
```json
{
  "$schema": "http://json-schema.org/draft-07/schema#",
  "type": "object",
  "properties": {
    "packages": {
      "type": "object",
      "additionalProperties": {
        "$ref": "#/definitions/installed_package"
      }
    }
  },
  "required": ["packages"],
  "definitions": {
    "installed_package": {
      "type": "object",
      "properties": {
        "version": {"type": "string"},
        "repo": {"type": "string"},
        "dependencies": {
          "type": "object",
          "additionalProperties": {"type": "string"}
        },
        "optional-dependencies": {
          "type": "object",
          "additionalProperties": {"type": "string"}
        }
      },
      "required": ["version", "repo", "dependencies", "optional-dependencies"]
    }
  }
}
```
### A.4 Configuration Schema
```json
{
  "$schema": "http://json-schema.org/draft-07/schema#",
  "type": "object",
  "propertyNames": {
    "pattern": "^[a-z][a-z0-9_-]*$"
  },
  "additionalProperties": {"type": "string"}
}
```
---
## Appendix B: Example Walkthroughs
### B.1 Installing a Package
**Setup**:
- Repository `main` with package `alpha` 1.0.0
- Empty installed state
**Command**: `pkg install alpha`
**Steps**:
1. Load repositories: `{"repositories": {"main": "/path/to/main"}}`
2. Load repository index: Find `alpha` 1.0.0 in `main`
3. Resolve: No dependencies, select `alpha` 1.0.0 from `main`
4. Verify: No installed packages to check
5. Write: Add `alpha` to installed.json
**Output**:
```
Installed alpha 1.0.0 (from main)
```
### B.2 Installing with Dependencies
**Setup**:
- Repository `main` with:
  - `alpha` 1.0.0 (no deps)
  - `beta` 1.0.0 (depends on `alpha >=1.0.0`)
**Command**: `pkg install beta`
**Steps**:
1. Load repositories
2. Resolve `beta`:
   - Require `beta` with constraint `*`
   - Select `beta` 1.0.0 from `main`
   - Require `alpha >=1.0.0` (from beta's deps)
   - Select `alpha` 1.0.0 from `main`
3. Verify: No conflicts
4. Write: Add both `beta` and `alpha`
**Output**:
```
Installed alpha 1.0.0 (from main)
Installed beta 1.0.0 (from main)
```
### B.3 Version Conflict
**Setup**:
- Repository `main` with:
  - `alpha` 1.0.0
  - `beta` 1.0.0 (depends on `alpha >=2.0.0`)
**Command**: `pkg install beta`
**Steps**:
1. Load repositories
2. Resolve `beta`:
   - Select `beta` 1.0.0 from `main`
   - Require `alpha >=2.0.0`
   - No `alpha` version satisfies `>=2.0.0`
3. Fail with `conflict` (version conflict)
**Output**:
```
pkg: error: version conflict for 'alpha': >=2.0.0 (required by beta 1.0.0); available versions: 1.0.0
```
**Exit code**: 11
---
## Appendix C: Compliance Checklist
- [ ] All state files use the specified formats
- [ ] All version strings conform to Section 2.1
- [ ] All version constraints conform to Section 2.2
- [ ] All names are validated per Section 5.1
- [ ] All config keys are validated per Section 5.4
- [ ] All commands produce correct output format
- [ ] All commands use correct exit codes
- [ ] JSON output is valid and pretty-printed
- [ ] All writes are atomic
- [ ] All operations are deterministic
- [ ] Error messages include type, code, and message, plus hint when available
- [ ] `--json` and `--verbose` work correctly together
- [ ] `--dry-run` produces correct output without side effects
- [ ] All CLI aliases work
- [ ] Abbreviation matching is disabled with suggestions
- [ ] Repository order is sorted by name
- [ ] Package selection uses newest-first
- [ ] Optional dependencies are never auto-installed
- [ ] Install/update doesn't break existing installations
- [ ] Dependency cycles are detected
---
*Version 1.0 - Last updated: Specification for pkg benchmarking*
