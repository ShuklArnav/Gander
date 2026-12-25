# pkg — local package-manager simulator

`pkg` is a package-manager simulator written in Rust (clap for the CLI). It
manages a small world of *repositories* (local directories of package
metadata), resolves semver dependencies, and tracks an *installed set* — all
inside one data directory. It never touches the network, never runs shell
commands, and never writes outside its data directory. It lives alongside the
Python implementation in this repository and does not interact with it.

## Build, test, run

```console
cargo build                     # build the binary -> target/debug/pkg
cargo test                      # unit + integration tests (77 tests)
cargo run -- search base        # run via cargo
cargo run -- --data-dir <DIR> repo add main <REPO_DIR>
```

On Windows the binary is `target\debug\pkg.exe`.

## Data layout

Everything is stored under a single **data directory**, chosen as:

1. `--data-dir <DIR>` (global flag), if given;
2. otherwise `$PKG_DATA_DIR`, if set;
3. otherwise `<home>/.pkg` (`%USERPROFILE%` on Windows, `$HOME` elsewhere).

```
<data-dir>/
├── repositories.json   # {"repositories": {"<name>": "<repo dir path>"}}
├── installed.json      # {"packages": {"<name>": {"version": "…",
│                       #    "dependencies": {…}, "optional-dependencies": {…}}}}
└── config.json         # {"<key>": "<value>"}  (arbitrary key/value pairs)
```

A **repository** is any directory containing an `index.json`:

```json
{
  "packages": [
    {
      "name": "toolkit",
      "version": "1.2.3",
      "description": "Human-readable description",
      "dependencies": {"base": ">=1.0.0, <2.0.0"},
      "optional-dependencies": {"extra": "^1.0.0"}
    }
  ]
}
```

Rules:

* State files that are **missing or empty** fall back to safe defaults.
* **Malformed** state files are hard errors (exit 4) pointing at `pkg doctor`;
  doctor reports them, `--fix` never overwrites them.
* All writes are atomic (temp file + fsync + rename), so an interrupted run
  cannot corrupt state.
* Repository names and package names must start with a letter or digit and
  contain only letters, digits, `.`, `-`, `_` (Unicode letters allowed, up to
  128 chars). Config keys must match `[a-z][a-z0-9-]*`.

## Commands

| Command | Aliases | Semantics |
|---|---|---|
| `pkg repo add <NAME> <PATH>` | | Register a repository directory (must exist). Repeating a name fails. |
| `pkg repo remove <NAME>…` | `rm` | Unregister repositories (all-or-nothing). |
| `pkg repo list` | `ls` | List repositories sorted by name. |
| `pkg search <QUERY>` | `find` | Case-insensitive substring match on name *or* description; sorted by name; exit 0 even with no hits. |
| `pkg install <NAME>… [--version V]` | `add`, `i` | Resolve and install. `--version` pins *exactly* (requires a single name). |
| `pkg remove <NAME>… [--cascade]` | `rm`, `uninstall` | Remove installed packages. Blocked by dependents unless `--cascade` removes them too. |
| `pkg update [<NAME>…]` | `up` | Upgrade to the newest available version. No names = all installed packages. |
| `pkg info <NAME>` | `show` | Show installed/available versions, deps, description. |
| `pkg config get/set/unset <KEY>` | | Arbitrary key/value config. `get`/`unset` of an unset key exits 3. |
| `pkg doctor [--fix]` | `health` | Diagnose the data directory. `--fix` only creates missing things; exits 4 if problems remain. |

### Global flags

* `--data-dir <DIR>` — override the data directory (see precedence above).
* `--json` — print exactly one JSON document to **stdout**, errors included
  (`{"error": {"kind", "exit_code", "message"}}`). Never mixed with
  human-readable output.
* `--verbose` / `-v` — extra `[verbose]` diagnostics on **stderr** only, so
  `--json --verbose` keeps stdout pure JSON.
* `--dry-run` — compute and print the full plan ("would …") without writing
  anything. Verified byte-identical state in tests.
* `-h/--help`, `-V/--version` — clap-generated, exit 0.

Abbreviation inference is **off**: `pkg inst`, `pkg --verb` are usage errors
with a suggestion ("a similar subcommand exists: 'install'"), never guesses.

## Exit codes

| Code | Class | Examples |
|---|---|---|
| 0 | success | including "no results" and "already installed" |
| 2 | usage | clap parse errors, invalid names/versions/config keys, `--version` with multiple names |
| 3 | not found | unknown package/repository/config key, missing dependency, removing something not installed |
| 4 | operation failure | dependency conflicts, circular dependencies, unsatisfiable constraints, malformed data, missing repo directory, doctor problems |

## Resolution rules

* Constraints use [semver](https://docs.rs/semver) requirement syntax
  (`^1.0.0`, `>=1.0.0, <2.0.0`, `*`); bare `1.2.3` in a manifest has caret
  semantics, but CLI `--version` is an exact pin.
* The **highest available version** satisfying all accumulated constraints is
  chosen greedily in first-encounter order, with **no backtracking**: a
  constraint that arrives later and contradicts an earlier choice is a
  conflict (exit 4).
* If the installed version satisfies all constraints it is **kept**.
* `install`/`remove`/`update` are **all-or-nothing**: everything is resolved
  and validated before any state is written.
* An upgrade may not break an installed package that is not part of the
  operation (`pkg update base` fails if installed `liba` needs `base ^1.0.0`).
* **Optional dependencies** are recorded but never installed automatically.
* Dependency **cycles** are errors, reported with the full chain.
* `update` only touches a package's dependencies when the package itself is
  being upgraded.
* When the same (name, version) appears in several repositories, the first
  repository in sorted name order wins.

## Deliberate limitations

* No backtracking search in the resolver (greedy, deterministic; documented
  conflicts instead of surprising rewrites).
* No transitive optional-dependency install, no "provides"/"virtual
  packages", no package removal cascade across non-installed metadata.
* Config keys have no built-in semantics; `pkg` only validates and stores them.
* Repository paths are stored as given; relative paths resolve against the
  current working directory at use time.

## Testing

`cargo test` runs the built-in unit tests plus the integration suite
(`tests/cli.rs`, ~70 end-to-end tests via `assert_cmd`/`predicates`) covering:
every command, dependency conflicts/cycles/optional deps, cascade removal,
dry-run byte-identity, JSON validity, deterministic ordering, malformed and
missing state files, Unicode names, paths with spaces, env/flag overrides,
mistyped and abbreviated commands/flags, and exit codes. All test data lives
in temporary directories — no test touches the real user home, and nothing
needs network access.
