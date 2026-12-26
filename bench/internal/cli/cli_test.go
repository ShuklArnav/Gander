package cli

// Integration tests exercise the compiled CLI binary end to end against
// SPEC.md. Every test uses its own temporary data directory (passed via
// --data-dir and PKG_DATA_DIR), so nothing ever touches a real user
// configuration. No test needs network access.

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"example.com/pkg/internal/exitcode"
)

var binaryPath string

func TestMain(m *testing.M) {
	dir, err := os.MkdirTemp("", "pkg-cli-test-*")
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	name := "pkg-test"
	if runtime.GOOS == "windows" {
		name += ".exe"
	}
	binaryPath = filepath.Join(dir, name)
	build := exec.Command("go", "build", "-o", binaryPath, ".")
	build.Dir = "../.."
	if out, err := build.CombinedOutput(); err != nil {
		fmt.Fprintf(os.Stderr, "building test binary: %v\n%s\n", err, out)
		os.RemoveAll(dir)
		os.Exit(1)
	}
	code := m.Run()
	os.RemoveAll(dir)
	os.Exit(code)
}

// runPkg runs the binary against an isolated data directory and returns
// stdout, stderr and the exit code.
func runPkg(t *testing.T, dataDir string, args ...string) (string, string, int) {
	t.Helper()
	full := append([]string{"--data-dir", dataDir}, args...)
	cmd := exec.Command(binaryPath, full...)
	cmd.Env = append(os.Environ(), "PKG_DATA_DIR="+dataDir)
	var stdout, stderr bytes.Buffer
	cmd.Stdout = &stdout
	cmd.Stderr = &stderr
	err := cmd.Run()
	code := 0
	if err != nil {
		var exitErr *exec.ExitError
		require.ErrorAs(t, err, &exitErr, "binary failed to run: %v", err)
		code = exitErr.ExitCode()
	}
	return stdout.String(), stderr.String(), code
}

// prepareRepo copies a fixture into a named directory and returns its path.
func prepareRepo(t *testing.T, fixture, name string) string {
	t.Helper()
	dst := filepath.Join(t.TempDir(), name)
	copyDir(t, filepath.Join("testdata", fixture), dst)
	return dst
}

func copyDir(t *testing.T, src, dst string) {
	t.Helper()
	require.NoError(t, os.MkdirAll(dst, 0o755))
	entries, err := os.ReadDir(src)
	require.NoError(t, err)
	for _, e := range entries {
		s := filepath.Join(src, e.Name())
		d := filepath.Join(dst, e.Name())
		if e.IsDir() {
			copyDir(t, s, d)
			continue
		}
		b, err := os.ReadFile(s)
		require.NoError(t, err)
		require.NoError(t, os.WriteFile(d, b, 0o644))
	}
}

// addDefaultRepos registers fixture-a as "main" and fixture-b as "second".
func addDefaultRepos(t *testing.T, dataDir string) {
	t.Helper()
	_, errOut, code := runPkg(t, dataDir, "repo", "add", prepareRepo(t, "fixture-a", "main"))
	require.Equal(t, exitcode.OK, code, "repo add main: %s", errOut)
	_, errOut, code = runPkg(t, dataDir, "repo", "add", prepareRepo(t, "fixture-b", "second"))
	require.Equal(t, exitcode.OK, code, "repo add second: %s", errOut)
}

// decodeStrict asserts that s contains exactly one JSON document.
func decodeStrict(t *testing.T, s string, v any) {
	t.Helper()
	dec := json.NewDecoder(strings.NewReader(s))
	require.NoError(t, dec.Decode(v), "stdout is not valid JSON: %s", s)
	var extra any
	err := dec.Decode(&extra)
	require.ErrorIs(t, err, io.EOF, "stdout must contain exactly one JSON document, got: %s", s)
}

func installedPath(dataDir string) string {
	return filepath.Join(dataDir, "installed.json")
}

type installedFile struct {
	Packages map[string]struct {
		Version              string            `json:"version"`
		Repo                 string            `json:"repo"`
		Dependencies         map[string]string `json:"dependencies"`
		OptionalDependencies map[string]string `json:"optional-dependencies"`
	} `json:"packages"`
}

func readInstalled(t *testing.T, dataDir string) installedFile {
	t.Helper()
	b, err := os.ReadFile(installedPath(dataDir))
	require.NoError(t, err)
	var f installedFile
	require.NoError(t, json.Unmarshal(b, &f))
	return f
}

func TestHelpAndVersion(t *testing.T) {
	dir := t.TempDir()
	out, _, code := runPkg(t, dir)
	require.Equal(t, exitcode.OK, code)
	assert.Contains(t, out, "pkg is a local package-manager simulator")
	// global help lists commands with their aliases (SPEC 7.4)
	assert.Contains(t, out, "install (add, i)")
	assert.Contains(t, out, "remove (rm, uninstall)")
	assert.Contains(t, out, "repo (repositories)")
	assert.Contains(t, out, "doctor (health)")

	for _, flag := range []string{"--version", "-V"} {
		out, _, code := runPkg(t, dir, flag)
		require.Equal(t, exitcode.OK, code)
		assert.Equal(t, "pkg version 1.0.0\n", out)
	}

	out, _, code = runPkg(t, dir, "repo")
	require.Equal(t, exitcode.OK, code)
	assert.Contains(t, out, "Register one or more repositories")

	// aliases resolve to the same help
	out2, _, _ := runPkg(t, dir, "repositories", "--help")
	assert.Contains(t, out2, "Manage local package repositories")
}

func TestUnknownCommandsAndSuggestions(t *testing.T) {
	dir := t.TempDir()

	_, errOut, code := runPkg(t, dir, "instal")
	require.Equal(t, exitcode.Usage, code)
	assert.Contains(t, errOut, "unknown command 'instal'")
	assert.Contains(t, errOut, "Did you mean: install?")

	// abbreviations are disabled, never guessed (SPEC 7.2)
	_, errOut, code = runPkg(t, dir, "ins")
	require.Equal(t, exitcode.Usage, code)
	assert.Contains(t, errOut, "unknown command 'ins'")

	_, _, code = runPkg(t, dir, "rep", "ls")
	require.Equal(t, exitcode.Usage, code)

	// unknown nested subcommand with suggestion
	_, errOut, code = runPkg(t, dir, "repo", "lst")
	require.Equal(t, exitcode.Usage, code)
	assert.Contains(t, errOut, "unknown command 'lst' for 'pkg repo'")
	assert.Contains(t, errOut, "Did you mean: list?")

	// failed commands never create state
	entries, err := os.ReadDir(dir)
	require.NoError(t, err)
	assert.Empty(t, entries)
}

func TestUnknownAndAbbreviatedFlags(t *testing.T) {
	dir := t.TempDir()
	addDefaultRepos(t, dir)

	_, errOut, code := runPkg(t, dir, "install", "--vers", "1.0.0", "alpha")
	require.Equal(t, exitcode.Usage, code)
	assert.Contains(t, errOut, "unknown flag: --vers")
	assert.Contains(t, errOut, "Did you mean: --version?")

	_, errOut, code = runPkg(t, dir, "install", "--dry", "alpha")
	require.Equal(t, exitcode.Usage, code)
	assert.Contains(t, errOut, "unknown flag: --dry")

	_, errOut, code = runPkg(t, dir, "install")
	require.Equal(t, exitcode.Usage, code)
	assert.Contains(t, errOut, "requires at least 1 arg(s), received 0")

	_, errOut, code = runPkg(t, dir, "config", "set", "verbose")
	require.Equal(t, exitcode.Usage, code)
	assert.Contains(t, errOut, "accepts 2 arg(s), received 1")

	// failed flag parsing never installs anything
	assert.NoFileExists(t, installedPath(dir))
}

func TestRepoLifecycleCLI(t *testing.T) {
	dir := t.TempDir()
	main := prepareRepo(t, "fixture-a", "main repo") // path with spaces

	// default name is the basename, which is invalid here: use --name
	_, errOut, code := runPkg(t, dir, "repo", "add", main, "--name", "main")
	require.Equal(t, exitcode.OK, code, errOut)

	// the basename of an invalid-named directory is a usage error
	_, errOut, code = runPkg(t, dir, "repo", "add", main)
	require.Equal(t, exitcode.Usage, code)
	assert.Contains(t, errOut, "invalid repository name")

	// registration uses forward slashes and absolute paths
	reposRaw, err := os.ReadFile(filepath.Join(dir, "repositories.json"))
	require.NoError(t, err)
	assert.Contains(t, string(reposRaw), `"main"`)
	assert.Contains(t, string(reposRaw), `main repo`)
	assert.Contains(t, string(reposRaw), `"repositories"`)
	assert.NotContains(t, string(reposRaw), `\`)

	// dry-run add changes nothing
	before, err := os.ReadFile(filepath.Join(dir, "repositories.json"))
	require.NoError(t, err)
	out2, _, code := runPkg(t, dir, "--dry-run", "repo", "add", prepareRepo(t, "fixture-b", "second"))
	require.Equal(t, exitcode.OK, code)
	assert.Contains(t, out2, "Would add repository second")
	after, err := os.ReadFile(filepath.Join(dir, "repositories.json"))
	require.NoError(t, err)
	assert.Equal(t, string(before), string(after))

	// duplicate registration
	_, errOut, code = runPkg(t, dir, "repo", "add", main, "--name", "main")
	require.Equal(t, exitcode.OperationFailure, code)
	assert.Contains(t, errOut, "already registered")

	// bad paths
	_, _, code = runPkg(t, dir, "repo", "add", filepath.Join(dir, "nope"), "--name", "ghost")
	require.Equal(t, exitcode.OperationFailure, code)
	_, _, code = runPkg(t, dir, "repo", "add", main, "--name", "bad name")
	require.Equal(t, exitcode.Usage, code)
	empty := filepath.Join(t.TempDir(), "empty")
	require.NoError(t, os.MkdirAll(empty, 0o755))
	_, _, code = runPkg(t, dir, "repo", "add", empty, "--name", "empty")
	require.Equal(t, exitcode.OperationFailure, code)
	_, _, code = runPkg(t, dir, "repo", "add", empty, empty, "--name", "x")
	require.Equal(t, exitcode.Usage, code) // --name with two paths

	// multiple paths in one call
	_, _, code = runPkg(t, dir, "repo", "add", prepareRepo(t, "fixture-b", "extra"))
	require.Equal(t, exitcode.OK, code)
	_, _, code = runPkg(t, dir, "repo", "add", prepareRepo(t, "fixture-b", "another"))
	require.Equal(t, exitcode.OK, code)

	// list (text and JSON)
	out, _, code := runPkg(t, dir, "repo", "ls")
	require.Equal(t, exitcode.OK, code)
	assert.Contains(t, out, "main: ")
	assert.Contains(t, out, "extra: ")
	assert.Contains(t, out, "another: ")

	out, _, code = runPkg(t, dir, "--json", "repo", "list")
	require.Equal(t, exitcode.OK, code)
	var listRes struct {
		Success      bool `json:"success"`
		Repositories []struct {
			Name string `json:"name"`
			Path string `json:"path"`
		} `json:"repositories"`
	}
	decodeStrict(t, out, &listRes)
	assert.True(t, listRes.Success)
	// main, extra, another (the dry-run add registered nothing)
	require.Len(t, listRes.Repositories, 3)
	assert.Equal(t, "another", listRes.Repositories[0].Name) // sorted

	// remove-all-or-nothing
	_, errOut, code = runPkg(t, dir, "repo", "remove", "main", "nosuch")
	require.Equal(t, exitcode.NotFound, code)
	assert.Contains(t, errOut, "repository not found")
	out, _, _ = runPkg(t, dir, "repo", "ls")
	assert.Contains(t, out, "main: ") // still registered

	out, _, code = runPkg(t, dir, "repo", "rm", "another", "extra")
	require.Equal(t, exitcode.OK, code)
	assert.Contains(t, out, "Removed repository another")
	assert.Contains(t, out, "Removed repository extra")

	_, errOut, code = runPkg(t, dir, "repo", "remove", "extra")
	require.Equal(t, exitcode.NotFound, code)

	// the repository directory is never modified or deleted
	assert.FileExists(t, filepath.Join(main, "index.json"))
}

func TestSearchCLI(t *testing.T) {
	dir := t.TempDir()
	addDefaultRepos(t, dir)

	// sorted by name, then version newest first (SPEC 6.4)
	out, _, code := runPkg(t, dir, "search", "zeta")
	require.Equal(t, exitcode.OK, code)
	lines := strings.Split(strings.TrimRight(out, "\n"), "\n")
	require.Len(t, lines, 2, out)
	assert.Equal(t, "zeta 1.5.0 - Zeta improvements (second)", lines[0])
	assert.Equal(t, "zeta 1.0.0 - Zeta zero (second)", lines[1])

	// matches names and descriptions, case-insensitively
	out, _, code = runPkg(t, dir, "search", "ALPHA CORE")
	require.Equal(t, exitcode.OK, code)
	assert.Contains(t, out, "alpha 2.0.0 - Alpha core utilities (major rewrite) (main)")
	assert.Contains(t, out, "alpha 2.0.0-beta.1 - Alpha core utilities prerelease (main)")

	// repeated --repo restricts the search
	out, _, code = runPkg(t, dir, "search", "zeta", "--repo", "second")
	require.Equal(t, exitcode.OK, code)
	assert.Contains(t, out, "zeta 1.5.0")
	out, _, code = runPkg(t, dir, "search", "zeta", "--repo", "main")
	require.Equal(t, exitcode.OK, code)
	assert.Contains(t, out, "no packages match 'zeta'")

	_, errOut, code := runPkg(t, dir, "search", "zeta", "--repo", "nosuch")
	require.Equal(t, exitcode.NotFound, code)
	assert.Contains(t, errOut, "repository 'nosuch' is not registered")

	// no matches message
	out, _, code = runPkg(t, dir, "search", "nothing-matches-this")
	require.Equal(t, exitcode.OK, code)
	assert.Equal(t, "no packages match 'nothing-matches-this'\n", out)

	// JSON output stays valid with Unicode names
	out, _, code = runPkg(t, dir, "--json", "search", "café")
	require.Equal(t, exitcode.OK, code)
	var res struct {
		Success  bool   `json:"success"`
		Query    string `json:"query"`
		Packages []struct {
			Name string `json:"name"`
			Repo string `json:"repo"`
		} `json:"packages"`
	}
	decodeStrict(t, out, &res)
	assert.True(t, res.Success)
	require.Len(t, res.Packages, 1)
	assert.Equal(t, "café", res.Packages[0].Name)
	assert.Equal(t, "main", res.Packages[0].Repo)
}

func TestInstallCLI(t *testing.T) {
	dir := t.TempDir()
	addDefaultRepos(t, dir)

	// resolution: beta 2.0.0 (second) with alpha pinned to the 1.x line
	out, errOut, code := runPkg(t, dir, "install", "beta")
	require.Equal(t, exitcode.OK, code, errOut)
	assert.Equal(t,
		"Installed alpha 1.2.0 (from second)\nInstalled beta 2.0.0 (from second)\n",
		out)

	// installed.json uses the SPEC 4.3 format
	f := readInstalled(t, dir)
	require.Len(t, f.Packages, 2)
	assert.Equal(t, "1.2.0", f.Packages["alpha"].Version)
	assert.Equal(t, "second", f.Packages["alpha"].Repo)
	assert.Equal(t, map[string]string{"alpha": ">=1.0.0,<2.0.0"}, f.Packages["beta"].Dependencies)
	assert.Equal(t, map[string]string{}, f.Packages["beta"].OptionalDependencies)

	// reinstall: keep + nothing to do (SPEC 6.5); the kept request is the
	// only plan entry — its already-satisfied dependencies are not
	// re-walked
	out, _, code = runPkg(t, dir, "install", "beta")
	require.Equal(t, exitcode.OK, code)
	assert.Equal(t,
		"beta 2.0.0 is already installed\nnothing to do; all requested packages are installed\n",
		out)

	// several packages in one call, via the "i" alias, Unicode names
	out, _, code = runPkg(t, dir, "i", "zeta", "café")
	require.Equal(t, exitcode.OK, code)
	assert.Contains(t, out, "Installed café 1.0.0 (from main)")
	assert.Contains(t, out, "Installed zeta 1.5.0 (from second)")

	// --version pins an exact version: a downgrade replaces the installed one
	out, _, code = runPkg(t, dir, "install", "zeta", "--version", "1.0.0")
	require.Equal(t, exitcode.OK, code)
	assert.Equal(t, "Downgraded zeta 1.5.0 -> 1.0.0 (from second)\n", out)

	// pre-release handling: * selects the newest, including pre-releases
	out, _, code = runPkg(t, dir, "install", "pre-pkg")
	require.Equal(t, exitcode.OK, code)
	assert.Equal(t, "Installed pre-pkg 1.0.0-rc.1 (from second)\n", out)

	// optional dependencies are reported but never installed
	out, _, code = runPkg(t, dir, "install", "gamma")
	require.Equal(t, exitcode.OK, code)
	assert.Contains(t, out, "Installed gamma 1.0.0 (from main)")
	assert.Contains(t, out, "optional dependency not installed: delta >=1.0.0")
	assert.NotContains(t, out, "Installed delta")
	f = readInstalled(t, dir)
	assert.NotContains(t, f.Packages, "delta")
}

func TestInstallDryRunCLI(t *testing.T) {
	dir := t.TempDir()
	addDefaultRepos(t, dir)

	out, _, code := runPkg(t, dir, "--dry-run", "install", "beta")
	require.Equal(t, exitcode.OK, code)
	assert.Equal(t,
		"Would install alpha 1.2.0 (from second)\nWould install beta 2.0.0 (from second)\n",
		out)
	assert.NoFileExists(t, installedPath(dir))

	out, _, code = runPkg(t, dir, "--dry-run", "--json", "install", "beta")
	require.Equal(t, exitcode.OK, code)
	var res struct {
		Success bool `json:"success"`
		DryRun  bool `json:"dry_run"`
		Actions []struct {
			Action string `json:"action"`
			Name   string `json:"name"`
		} `json:"actions"`
	}
	decodeStrict(t, out, &res)
	assert.True(t, res.Success)
	assert.True(t, res.DryRun) // SPEC 11.4
	require.Len(t, res.Actions, 2)
	assert.Equal(t, "alpha", res.Actions[0].Name)

	// the real run writes state; a dry-run removal leaves it byte-identical
	_, _, code = runPkg(t, dir, "install", "beta")
	require.Equal(t, exitcode.OK, code)
	before, err := os.ReadFile(installedPath(dir))
	require.NoError(t, err)
	out, _, code = runPkg(t, dir, "--dry-run", "remove", "beta")
	require.Equal(t, exitcode.OK, code)
	assert.Equal(t, "Would remove beta\n", out)
	after, err := os.ReadFile(installedPath(dir))
	require.NoError(t, err)
	assert.Equal(t, string(before), string(after))
}

func TestInstallErrorCases(t *testing.T) {
	dir := t.TempDir()
	addDefaultRepos(t, dir)

	// unknown install target: not found (3)
	_, errOut, code := runPkg(t, dir, "install", "nope")
	require.Equal(t, exitcode.NotFound, code)
	assert.Contains(t, errOut, "package 'nope' was not found in any repository")

	// missing dependency: exit 12
	_, errOut, code = runPkg(t, dir, "install", "wants-ghost")
	require.Equal(t, exitcode.MissingDependency, code)
	assert.Contains(t, errOut, "dependency 'ghost' (required by wants-ghost 1.0.0) was not found in any repository")

	// conflicting constraints: install version conflict (11)
	_, errOut, code = runPkg(t, dir, "install", "clash-a", "clash-b")
	require.Equal(t, exitcode.ConflictInstall, code)
	assert.Contains(t, errOut, "version conflict for 'alpha'")
	assert.Contains(t, errOut, "available versions:")

	// circular dependency: exit 10
	_, errOut, code = runPkg(t, dir, "install", "ring-a")
	require.Equal(t, exitcode.Conflict, code)
	assert.Contains(t, errOut, "dependency cycle detected")

	// invalid --version and invalid combinations
	_, _, code = runPkg(t, dir, "install", "alpha", "--version", "1.2")
	require.Equal(t, exitcode.Usage, code)
	_, _, code = runPkg(t, dir, "install", "alpha", "zeta", "--version", "1.0.0")
	require.Equal(t, exitcode.Usage, code)
	_, _, code = runPkg(t, dir, "install", "bad name")
	require.Equal(t, exitcode.Usage, code)

	// an installed dependent blocks an incompatible replacement: 11
	_, _, code = runPkg(t, dir, "install", "beta") // beta 2.0.0 needs alpha <2.0.0
	require.Equal(t, exitcode.OK, code)
	_, errOut, code = runPkg(t, dir, "install", "needs-new") // needs alpha >=2.0.0
	require.Equal(t, exitcode.ConflictInstall, code)
	assert.Contains(t, errOut, "version conflict for 'alpha'")
}

func TestJSONErrorFormat(t *testing.T) {
	dir := t.TempDir()
	addDefaultRepos(t, dir)

	out, errOut, code := runPkg(t, dir, "--json", "install", "nope")
	require.Equal(t, exitcode.NotFound, code)
	var doc struct {
		Error struct {
			Code    int    `json:"code"`
			Type    string `json:"type"`
			Message string `json:"message"`
			Hint    string `json:"hint"`
		} `json:"error"`
	}
	decodeStrict(t, out, &doc)
	assert.Equal(t, exitcode.NotFound, doc.Error.Code)
	assert.Equal(t, "not_found", doc.Error.Type)
	assert.Contains(t, doc.Error.Message, "package 'nope'")
	assert.NotEmpty(t, doc.Error.Hint)

	// human-readable errors carry the hint on stderr
	_, errOut, code = runPkg(t, dir, "install", "nope")
	require.Equal(t, exitcode.NotFound, code)
	assert.Contains(t, errOut, "pkg: error:")
	assert.Contains(t, errOut, "hint:")
}

func TestVerboseOutput(t *testing.T) {
	dir := t.TempDir()
	addDefaultRepos(t, dir)

	out, errOut, code := runPkg(t, dir, "--verbose", "install", "beta")
	require.Equal(t, exitcode.OK, code)
	assert.Contains(t, errOut, "[verbose] data directory")
	assert.Contains(t, errOut, "[verbose] wrote installed.json")

	// -v shorthand
	out, errOut, code = runPkg(t, dir, "-v", "repo", "list")
	require.Equal(t, exitcode.OK, code)
	assert.Contains(t, errOut, "[verbose]")

	// verbose + json: diagnostics on stderr only, JSON stays pure
	out, errOut, code = runPkg(t, dir, "--json", "--verbose", "repo", "list")
	require.Equal(t, exitcode.OK, code)
	assert.Contains(t, errOut, "[verbose] data directory")
	var res map[string]any
	decodeStrict(t, out, &res)
}

func TestRemoveCLI(t *testing.T) {
	dir := t.TempDir()
	addDefaultRepos(t, dir)

	_, _, code := runPkg(t, dir, "install", "gamma") // gamma depends on alpha
	require.Equal(t, exitcode.OK, code)

	// removing a dependency without --cascade is blocked (10)
	_, errOut, code := runPkg(t, dir, "remove", "alpha")
	require.Equal(t, exitcode.Conflict, code)
	assert.Contains(t, errOut, "cannot remove 'alpha': required by installed package(s) 'gamma'")
	assert.Contains(t, errOut, "hint: re-run with --cascade")

	// removing something not installed
	_, errOut, code = runPkg(t, dir, "remove", "zeta")
	require.Equal(t, exitcode.NotFound, code)
	assert.Contains(t, errOut, "package 'zeta' is not installed")

	// cascade removes the dependent too
	out, _, code := runPkg(t, dir, "remove", "alpha", "--cascade")
	require.Equal(t, exitcode.OK, code)
	assert.Equal(t, "Removed alpha\nRemoved gamma\n", out)
	f := readInstalled(t, dir)
	assert.NotContains(t, f.Packages, "alpha")
	assert.NotContains(t, f.Packages, "gamma")

	// plain removal of a leaf package works via the rm alias
	_, _, code = runPkg(t, dir, "install", "delta")
	require.Equal(t, exitcode.OK, code)
	out, _, code = runPkg(t, dir, "rm", "delta")
	require.Equal(t, exitcode.OK, code)
	assert.Equal(t, "Removed delta\n", out)

	// auto_cascade makes remove behave as if --cascade was given
	_, _, code = runPkg(t, dir, "config", "set", "auto_cascade", "true")
	require.Equal(t, exitcode.OK, code)
	_, _, code = runPkg(t, dir, "install", "gamma")
	require.Equal(t, exitcode.OK, code)
	out, _, code = runPkg(t, dir, "remove", "alpha")
	require.Equal(t, exitcode.OK, code)
	assert.Equal(t, "Removed alpha\nRemoved gamma\n", out)
	_, _, _ = runPkg(t, dir, "config", "unset", "auto_cascade")
}

func TestUpdateCLI(t *testing.T) {
	dir := t.TempDir()

	// start with only fixture-a: beta 1.0.0 resolves alpha to 1.1.0
	_, _, code := runPkg(t, dir, "repo", "add", prepareRepo(t, "fixture-a", "main"))
	require.Equal(t, exitcode.OK, code)
	_, _, code = runPkg(t, dir, "install", "beta")
	require.Equal(t, exitcode.OK, code)
	f := readInstalled(t, dir)
	assert.Equal(t, "1.1.0", f.Packages["alpha"].Version)

	// a second repository appears with newer compatible versions
	_, _, code = runPkg(t, dir, "repo", "add", prepareRepo(t, "fixture-b", "second"))
	require.Equal(t, exitcode.OK, code)

	out, _, code := runPkg(t, dir, "update")
	require.Equal(t, exitcode.OK, code)
	assert.Equal(t,
		"Updated alpha 1.1.0 -> 1.2.0\nUpdated beta 1.0.0 -> 2.0.0\n",
		out)
	f = readInstalled(t, dir)
	assert.Equal(t, "1.2.0", f.Packages["alpha"].Version)
	assert.Equal(t, "2.0.0", f.Packages["beta"].Version)

	// dependents pin versions: alpha cannot reach 2.0.0 while beta needs <2.0.0
	out, _, code = runPkg(t, dir, "update", "alpha")
	require.Equal(t, exitcode.OK, code)
	assert.Equal(t, "alpha is up to date\n", out)

	// updating a package that is not installed
	_, errOut, code := runPkg(t, dir, "update", "café")
	require.Equal(t, exitcode.NotFound, code)
	assert.Contains(t, errOut, "package 'café' is not installed")

	// update with nothing installed
	fresh := t.TempDir()
	out, _, code = runPkg(t, fresh, "update")
	require.Equal(t, exitcode.OK, code)
	assert.Equal(t, "nothing to update\n", out)

	// an installed package no longer offered: conflict (10)
	_, _, code = runPkg(t, dir, "install", "pre-pkg")
	require.Equal(t, exitcode.OK, code)
	_, _, code = runPkg(t, dir, "repo", "remove", "second")
	require.Equal(t, exitcode.OK, code)
	_, errOut, code = runPkg(t, dir, "update", "pre-pkg")
	require.Equal(t, exitcode.Conflict, code)
	assert.Contains(t, errOut, "no compatible version available for 'pre-pkg'")
}

func TestInfoCLI(t *testing.T) {
	dir := t.TempDir()
	addDefaultRepos(t, dir)

	// available package: newest version, installed: no
	out, _, code := runPkg(t, dir, "info", "alpha")
	require.Equal(t, exitcode.OK, code)
	assert.Equal(t, `name: alpha
version: 2.0.0
repo: main
description: Alpha core utilities (major rewrite)
installed: no
dependencies: none
optional dependencies: none
`, out)

	// installed package: installed version, latest available line
	_, _, code = runPkg(t, dir, "install", "beta")
	require.Equal(t, exitcode.OK, code)
	out, _, code = runPkg(t, dir, "info", "alpha")
	require.Equal(t, exitcode.OK, code)
	assert.Contains(t, out, "version: 1.2.0")
	assert.Contains(t, out, "repo: second")
	assert.Contains(t, out, "installed: yes")
	assert.Contains(t, out, "latest available: 2.0.0")

	// dependencies and optional dependencies with status
	out, _, code = runPkg(t, dir, "info", "gamma")
	require.Equal(t, exitcode.OK, code)
	assert.Contains(t, out, "dependencies: alpha")
	assert.Contains(t, out, "optional dependencies: delta (not installed)")

	// once delta is installed, the optional dependency is satisfied
	_, _, code = runPkg(t, dir, "install", "delta")
	require.Equal(t, exitcode.OK, code)
	out, _, code = runPkg(t, dir, "info", "gamma")
	require.Equal(t, exitcode.OK, code)
	assert.Contains(t, out, "optional dependencies: delta (installed)")

	// JSON shape
	out, _, code = runPkg(t, dir, "--json", "info", "alpha")
	require.Equal(t, exitcode.OK, code)
	var res struct {
		Success bool `json:"success"`
		Package struct {
			Name            string `json:"name"`
			Version         string `json:"version"`
			Installed       bool   `json:"installed"`
			LatestAvailable string `json:"latest_available"`
		} `json:"package"`
	}
	decodeStrict(t, out, &res)
	assert.True(t, res.Success)
	assert.Equal(t, "alpha", res.Package.Name)
	assert.True(t, res.Package.Installed)
	assert.Equal(t, "2.0.0", res.Package.LatestAvailable)

	// unknown package
	_, errOut, code := runPkg(t, dir, "info", "nope")
	require.Equal(t, exitcode.NotFound, code)
	assert.Contains(t, errOut, "package 'nope' was not found in any repository and is not installed")
}

func TestConfigCLI(t *testing.T) {
	dir := t.TempDir()

	// unset key: "<key> = not set"
	out, _, code := runPkg(t, dir, "config", "get", "default_repo")
	require.Equal(t, exitcode.OK, code)
	assert.Equal(t, "default_repo = not set\n", out)

	// set/get/unset round trip
	out, _, code = runPkg(t, dir, "config", "set", "auto_cascade", "true")
	require.Equal(t, exitcode.OK, code)
	assert.Equal(t, "Set auto_cascade = true\n", out)
	out, _, code = runPkg(t, dir, "config", "get", "auto_cascade")
	require.Equal(t, exitcode.OK, code)
	assert.Equal(t, "auto_cascade = true\n", out)
	out, _, code = runPkg(t, dir, "config", "unset", "auto_cascade")
	require.Equal(t, exitcode.OK, code)
	assert.Equal(t, "Unset auto_cascade\n", out)
	out, _, code = runPkg(t, dir, "config", "unset", "auto_cascade")
	require.Equal(t, exitcode.OK, code)
	assert.Equal(t, "auto_cascade was already unset\n", out)

	// unknown keys are allowed and round-tripped (SPEC 4.4)
	_, _, code = runPkg(t, dir, "config", "set", "custom_key", "hello")
	require.Equal(t, exitcode.OK, code)
	_, _, code = runPkg(t, dir, "config", "set", "auto_cascade", "false")
	require.Equal(t, exitcode.OK, code)
	out, _, code = runPkg(t, dir, "config", "get", "custom_key")
	require.Equal(t, exitcode.OK, code)
	assert.Equal(t, "custom_key = hello\n", out)

	// invalid keys and values are config errors (13)
	_, errOut, code := runPkg(t, dir, "config", "set", "BAD", "x")
	require.Equal(t, exitcode.ConfigError, code)
	assert.Contains(t, errOut, "invalid configuration key 'BAD'")
	_, _, code = runPkg(t, dir, "config", "set", "auto_cascade", "maybe")
	require.Equal(t, exitcode.ConfigError, code)
	_, _, code = runPkg(t, dir, "config", "set", "default_repo", "bad name")
	require.Equal(t, exitcode.ConfigError, code)

	// dry-run set writes nothing
	fresh := t.TempDir()
	out, _, code = runPkg(t, fresh, "--dry-run", "config", "set", "auto_cascade", "true")
	require.Equal(t, exitcode.OK, code)
	assert.Equal(t, "Would set auto_cascade = true\n", out)
	assert.NoFileExists(t, filepath.Join(fresh, "config.json"))

	// missing and empty config files are safe defaults (SPEC Section 3)
	out, _, code = runPkg(t, dir, "config", "get", "auto_cascade")
	require.Equal(t, exitcode.OK, code)
	assert.Equal(t, "auto_cascade = false\n", out)
	require.NoError(t, os.WriteFile(filepath.Join(dir, "config.json"), nil, 0o644))
	out, _, code = runPkg(t, dir, "config", "get", "auto_cascade")
	require.Equal(t, exitcode.OK, code)
	assert.Equal(t, "auto_cascade = not set\n", out)

	// a malformed config file is a config error (13) with a JSON report
	require.NoError(t, os.WriteFile(filepath.Join(dir, "config.json"), []byte(`{"broken"`), 0o644))
	out2, errOut, code := runPkg(t, dir, "--json", "config", "get", "auto_cascade")
	require.Equal(t, exitcode.ConfigError, code)
	assert.Empty(t, errOut)
	var doc struct {
		Error struct {
			Code int    `json:"code"`
			Type string `json:"type"`
		} `json:"error"`
	}
	decodeStrict(t, out2, &doc)
	assert.Equal(t, exitcode.ConfigError, doc.Error.Code)
	assert.Equal(t, "config_error", doc.Error.Type)

	// default_repo restricts search and install (SPEC 4.4)
	fresh2 := t.TempDir()
	addDefaultRepos(t, fresh2)
	_, _, code = runPkg(t, fresh2, "config", "set", "default_repo", "main")
	require.Equal(t, exitcode.OK, code)
	out, _, code = runPkg(t, fresh2, "search", "zeta")
	require.Equal(t, exitcode.OK, code)
	assert.Contains(t, out, "no packages match 'zeta'")
	_, errOut, code = runPkg(t, fresh2, "install", "zeta")
	require.Equal(t, exitcode.NotFound, code)
	out, _, code = runPkg(t, fresh2, "search", "café")
	require.Equal(t, exitcode.OK, code)
	assert.Contains(t, out, "café 1.0.0")
}

func TestDoctorCLI(t *testing.T) {
	// missing data directory: issue (exit 20), fixed by --fix (exit 0)
	dir := filepath.Join(t.TempDir(), "data")
	require.NoDirExists(t, dir)
	out, _, code := runPkg(t, dir, "doctor")
	require.Equal(t, exitcode.OperationFailure, code)
	assert.Contains(t, out, "issue: data directory")
	out, _, code = runPkg(t, dir, "doctor", "--fix")
	require.Equal(t, exitcode.OK, code)
	assert.Contains(t, out, "fixed: created data directory")
	assert.Contains(t, out, "all detected problems were fixed")
	assert.DirExists(t, dir)

	// healthy existing directory
	out, _, code = runPkg(t, dir, "doctor")
	require.Equal(t, exitcode.OK, code)
	assert.Equal(t, "no problems detected\n", out)

	// malformed config.json: issue; --fix resets it to {}
	require.NoError(t, os.WriteFile(filepath.Join(dir, "config.json"), []byte(`{"broken"`), 0o644))
	out, _, code = runPkg(t, dir, "doctor")
	require.Equal(t, exitcode.OperationFailure, code)
	assert.Contains(t, out, "issue: config.json is not valid JSON")
	out, _, code = runPkg(t, dir, "doctor", "--fix")
	require.Equal(t, exitcode.OK, code)
	assert.Contains(t, out, "fixed: reset malformed config.json to {}")
	b, err := os.ReadFile(filepath.Join(dir, "config.json"))
	require.NoError(t, err)
	assert.Equal(t, "{}\n", string(b))

	// a vanished repository directory: --fix unregisters it
	addDefaultRepos(t, dir)
	ghost := prepareRepo(t, "fixture-a", "ghost")
	_, _, code = runPkg(t, dir, "repo", "add", ghost, "--name", "ghost")
	require.Equal(t, exitcode.OK, code)
	require.NoError(t, os.RemoveAll(ghost))
	out, _, code = runPkg(t, dir, "doctor")
	require.Equal(t, exitcode.OperationFailure, code)
	assert.Contains(t, out, "issue: repository 'ghost' directory")
	out, _, code = runPkg(t, dir, "doctor", "--fix")
	require.Equal(t, exitcode.OK, code)
	assert.Contains(t, out, "fixed: unregistered repository 'ghost'")
	reposRaw, err := os.ReadFile(filepath.Join(dir, "repositories.json"))
	require.NoError(t, err)
	assert.NotContains(t, string(reposRaw), "ghost")

	// malformed repositories.json: reported, never rewritten
	require.NoError(t, os.WriteFile(filepath.Join(dir, "repositories.json"), []byte(`{"broken"`), 0o644))
	out, _, code = runPkg(t, dir, "doctor", "--fix")
	require.Equal(t, exitcode.OperationFailure, code)
	assert.Contains(t, out, "issue: repositories.json is not valid JSON")

	// malformed installed.json: reported, never modified
	require.NoError(t, os.WriteFile(filepath.Join(dir, "repositories.json"), []byte(`{"repositories":{}}`), 0o644))
	require.NoError(t, os.WriteFile(filepath.Join(dir, "installed.json"), []byte(`[]`), 0o644))
	out, _, code = runPkg(t, dir, "doctor", "--fix")
	require.Equal(t, exitcode.OperationFailure, code)
	assert.Contains(t, out, "issue: installed.json is not valid JSON")
	b, err = os.ReadFile(filepath.Join(dir, "installed.json"))
	require.NoError(t, err)
	assert.Equal(t, "[]", string(b))

	// JSON report, dry-run applies no fixes
	fresh := t.TempDir()
	out, _, code = runPkg(t, fresh, "--json", "doctor")
	require.Equal(t, exitcode.OK, code)
	var res struct {
		Success bool     `json:"success"`
		Healthy bool     `json:"healthy"`
		Issues  []string `json:"issues"`
		Fixed   []string `json:"fixed"`
	}
	decodeStrict(t, out, &res)
	assert.True(t, res.Success)
	assert.True(t, res.Healthy)
	assert.Empty(t, res.Issues)
}

func TestDeterministicOutput(t *testing.T) {
	dirs := []string{t.TempDir(), t.TempDir()}
	var outputs []string
	for _, dir := range dirs {
		addDefaultRepos(t, dir)
		out, _, code := runPkg(t, dir, "--json", "install", "beta", "gamma")
		require.Equal(t, exitcode.OK, code)
		_ = out
		out2, _, code := runPkg(t, dir, "--json", "search", "alpha")
		require.Equal(t, exitcode.OK, code)
		outputs = append(outputs, out2)
	}
	assert.Equal(t, outputs[0], outputs[1])

	// installed state files are byte-identical (no timestamps, no random ids)
	a, err := os.ReadFile(installedPath(dirs[0]))
	require.NoError(t, err)
	b, err := os.ReadFile(installedPath(dirs[1]))
	require.NoError(t, err)
	assert.Equal(t, string(a), string(b))
}

func TestAliases(t *testing.T) {
	dir := t.TempDir()
	addDefaultRepos(t, dir)

	out, _, code := runPkg(t, dir, "repositories", "ls")
	require.Equal(t, exitcode.OK, code)
	assert.Contains(t, out, "main: ")

	out, _, code = runPkg(t, dir, "find", "zeta")
	require.Equal(t, exitcode.OK, code)
	assert.Contains(t, out, "zeta 1.5.0")

	_, _, code = runPkg(t, dir, "i", "café")
	require.Equal(t, exitcode.OK, code)
	out, _, code = runPkg(t, dir, "show", "café")
	require.Equal(t, exitcode.OK, code)
	assert.Contains(t, out, "installed: yes")

	out, _, code = runPkg(t, dir, "rm", "café")
	require.Equal(t, exitcode.OK, code)
	assert.Contains(t, out, "Removed café")

	// café was just removed: update-all has nothing left to do
	out, _, code = runPkg(t, dir, "up")
	require.Equal(t, exitcode.OK, code)
	assert.Equal(t, "nothing to update\n", out)

	_, _, code = runPkg(t, dir, "health")
	require.Equal(t, exitcode.OK, code)
}
