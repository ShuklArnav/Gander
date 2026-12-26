package app

import (
	"encoding/json"
	"os"
	"path/filepath"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"example.com/pkg/internal/exitcode"
	"example.com/pkg/internal/model"
	"example.com/pkg/internal/store"
)

// writeRepo creates a repository directory with the given packages.
func writeRepo(t *testing.T, dir, name string, packages []model.Package) string {
	t.Helper()
	repo := filepath.Join(dir, name)
	require.NoError(t, os.MkdirAll(repo, 0o755))
	b, err := json.Marshal(model.Index{Packages: packages})
	require.NoError(t, err)
	require.NoError(t, os.WriteFile(filepath.Join(repo, store.IndexFile), b, 0o644))
	return repo
}

func alpha() model.Package {
	return model.Package{Name: "alpha", Version: "1.0.0", Description: "Alpha"}
}

func newTestApp(t *testing.T) *App {
	t.Helper()
	return New(t.TempDir())
}

// requireCode asserts the documented exit code of an error.
func requireCode(t *testing.T, err error, code int) *exitcode.Error {
	t.Helper()
	require.Error(t, err)
	var e *exitcode.Error
	require.ErrorAs(t, err, &e)
	assert.Equal(t, code, e.Code, "message: %s", e.Msg)
	return e
}

func TestRepoLifecycle(t *testing.T) {
	a := newTestApp(t)
	dir := t.TempDir()
	// path containing a space, registered under an explicit valid name
	repo := writeRepo(t, dir, "repo one", []model.Package{alpha()})

	infos, err := a.RepoAdd([]string{repo}, "r", false)
	require.NoError(t, err)
	require.Len(t, infos, 1)
	assert.Equal(t, "r", infos[0].Name)
	assert.Equal(t, 1, infos[0].Packages)
	assert.Contains(t, infos[0].Path, "repo one")

	// duplicate name
	_, err = a.RepoAdd([]string{repo}, "r", false)
	requireCode(t, err, exitcode.OperationFailure)

	// unknown remove
	_, err = a.RepoRemove([]string{"nope"}, false)
	requireCode(t, err, exitcode.NotFound)

	// invalid name
	_, err = a.RepoAdd([]string{repo}, "bad name", false)
	requireCode(t, err, exitcode.Usage)

	// missing directory
	_, err = a.RepoAdd([]string{filepath.Join(dir, "missing")}, "r2", false)
	requireCode(t, err, exitcode.OperationFailure)

	// --name with several paths is a usage error
	_, err = a.RepoAdd([]string{repo, repo}, "r3", false)
	requireCode(t, err, exitcode.Usage)

	// remove-all-or-nothing: one unknown name cancels the removal
	_, err = a.RepoRemove([]string{"r", "nope"}, false)
	requireCode(t, err, exitcode.NotFound)
	list, err := a.RepoList()
	require.NoError(t, err)
	require.Len(t, list, 1)

	removed, err := a.RepoRemove([]string{"r"}, false)
	require.NoError(t, err)
	require.Len(t, removed, 1)
	list, err = a.RepoList()
	require.NoError(t, err)
	assert.Empty(t, list)

	// the repository directory is never touched
	assert.FileExists(t, filepath.Join(repo, store.IndexFile))
}

func TestRepoAddBasenameAndMultiPath(t *testing.T) {
	a := newTestApp(t)
	dir := t.TempDir()
	main := writeRepo(t, dir, "main", []model.Package{alpha()})
	extra := writeRepo(t, dir, "extra", []model.Package{
		{Name: "zeta", Version: "1.0.0"},
	})

	// name defaults to the directory basename
	infos, err := a.RepoAdd([]string{main}, "", false)
	require.NoError(t, err)
	assert.Equal(t, "main", infos[0].Name)

	// several paths in one atomic call
	infos, err = a.RepoAdd([]string{extra}, "", false)
	require.NoError(t, err)
	assert.Equal(t, "extra", infos[0].Name)

	list, err := a.RepoList()
	require.NoError(t, err)
	assert.Equal(t, []string{"extra", "main"}, []string{list[0].Name, list[1].Name})
}

func TestRepoAddDryRunChangesNothing(t *testing.T) {
	a := newTestApp(t)
	repo := writeRepo(t, t.TempDir(), "r", []model.Package{alpha()})
	infos, err := a.RepoAdd([]string{repo}, "dry", true)
	require.NoError(t, err)
	assert.Equal(t, "dry", infos[0].Name)
	assert.NoFileExists(t, a.file(store.ReposFile))
}

func TestInstalledFileFormat(t *testing.T) {
	a := newTestApp(t)
	repo := writeRepo(t, t.TempDir(), "main", []model.Package{
		{Name: "beta", Version: "1.0.0", Dependencies: map[string]string{"alpha": ">=1.0.0,<2.0.0"}},
		{Name: "alpha", Version: "1.0.0"},
	})
	_, err := a.RepoAdd([]string{repo}, "main", false)
	require.NoError(t, err)

	_, err = a.Install([]string{"beta"}, "", nil, false)
	require.NoError(t, err)

	b, err := os.ReadFile(a.file(store.InstalledFile))
	require.NoError(t, err)
	var f model.InstalledFile
	require.NoError(t, json.Unmarshal(b, &f))
	require.Len(t, f.Packages, 2)
	betaEntry := f.Packages["beta"]
	assert.Equal(t, "1.0.0", betaEntry.Version)
	assert.Equal(t, "main", betaEntry.Repo)
	assert.Equal(t, map[string]string{"alpha": ">=1.0.0,<2.0.0"}, betaEntry.Dependencies)
	assert.Equal(t, map[string]string{}, betaEntry.OptionalDependencies)
}

func TestInstallKeepUpgradeDowngrade(t *testing.T) {
	a := newTestApp(t)
	repo := writeRepo(t, t.TempDir(), "main", []model.Package{
		{Name: "zeta", Version: "1.0.0"},
		{Name: "zeta", Version: "1.5.0"},
		{Name: "alpha", Version: "1.0.0"},
		{Name: "alpha", Version: "1.5.0"},
		{Name: "alpha", Version: "2.0.0"},
	})
	_, err := a.RepoAdd([]string{repo}, "main", false)
	require.NoError(t, err)

	res, err := a.Install([]string{"zeta"}, "", nil, false)
	require.NoError(t, err)
	require.Len(t, res.Actions, 1)
	assert.Equal(t, "install", res.Actions[0].Kind)
	assert.Equal(t, "1.5.0", res.Actions[0].Version)

	// re-request: keep, no state change
	res, err = a.Install([]string{"zeta"}, "", nil, true)
	require.NoError(t, err)
	assert.Equal(t, "keep", res.Actions[0].Kind)
	assert.False(t, res.Changed())

	// pinned downgrade replaces the installed version
	res, err = a.Install([]string{"zeta"}, "1.0.0", nil, false)
	require.NoError(t, err)
	assert.Equal(t, "downgrade", res.Actions[0].Kind)
	assert.Equal(t, "1.5.0", res.Actions[0].From)
	assert.Equal(t, "1.0.0", res.Actions[0].Version)

	// --version with several packages is a usage error
	_, err = a.Install([]string{"alpha", "zeta"}, "1.0.0", nil, false)
	requireCode(t, err, exitcode.Usage)
	_, err = a.Install([]string{"alpha"}, "nope", nil, false)
	requireCode(t, err, exitcode.Usage)
}

func TestInstallRemoveCascade(t *testing.T) {
	a := newTestApp(t)
	repo := writeRepo(t, t.TempDir(), "main", []model.Package{
		{Name: "alpha", Version: "1.0.0"},
		{Name: "beta", Version: "1.0.0", Dependencies: map[string]string{"alpha": ">=1.0.0,<2.0.0"}},
		{Name: "gamma", Version: "1.0.0", Dependencies: map[string]string{"beta": ">=1.0.0,<2.0.0"}},
	})
	_, err := a.RepoAdd([]string{repo}, "main", false)
	require.NoError(t, err)

	res, err := a.Install([]string{"gamma"}, "", nil, false)
	require.NoError(t, err)
	require.Len(t, res.Actions, 3)
	assert.Equal(t, []string{"alpha", "beta", "gamma"}, []string{
		res.Actions[0].Name, res.Actions[1].Name, res.Actions[2].Name})

	// removal without cascade is blocked by the direct dependent (10)
	_, err = a.Remove([]string{"alpha"}, false, false)
	e := requireCode(t, err, exitcode.Conflict)
	assert.Contains(t, e.Msg, "required by installed package(s) 'beta'")
	assert.Contains(t, e.Hint, "--cascade")

	// cascade removes the whole dependent chain
	res2, err := a.Remove([]string{"alpha"}, true, false)
	require.NoError(t, err)
	require.Len(t, res2.Removed, 3)
	installed, err := a.LoadInstalled()
	require.NoError(t, err)
	assert.Empty(t, installed)

	// auto_cascade behaves as --cascade
	_, err = a.Install([]string{"gamma"}, "", nil, false)
	require.NoError(t, err)
	_, err = a.ConfigSet("auto_cascade", "true", false)
	require.NoError(t, err)
	res3, err := a.Remove([]string{"alpha"}, false, false)
	require.NoError(t, err)
	assert.True(t, res3.Cascade)
	require.Len(t, res3.Removed, 3)
}

func TestInstallMissingAndConflicts(t *testing.T) {
	a := newTestApp(t)
	repo := writeRepo(t, t.TempDir(), "main", []model.Package{
		{Name: "alpha", Version: "1.0.0"},
		{Name: "a", Version: "1.0.0", Dependencies: map[string]string{"alpha": ">=1.0.0,<2.0.0"}},
		{Name: "b", Version: "1.0.0", Dependencies: map[string]string{"alpha": ">=2.0.0"}},
		{Name: "wants-ghost", Version: "1.0.0", Dependencies: map[string]string{"ghost": ">=1.0.0"}},
		{Name: "ring-a", Version: "1.0.0", Dependencies: map[string]string{"ring-b": "*"}},
		{Name: "ring-b", Version: "1.0.0", Dependencies: map[string]string{"ring-a": "*"}},
	})
	_, err := a.RepoAdd([]string{repo}, "main", false)
	require.NoError(t, err)

	_, err = a.Install([]string{"nope"}, "", nil, false)
	requireCode(t, err, exitcode.NotFound)

	// a missing dependency is exit 12
	_, err = a.Install([]string{"wants-ghost"}, "", nil, false)
	e := requireCode(t, err, exitcode.MissingDependency)
	assert.Contains(t, e.Msg, "'ghost'")

	// a version conflict during install is exit 11
	_, err = a.Install([]string{"a", "b"}, "", nil, false)
	e = requireCode(t, err, exitcode.ConflictInstall)
	assert.Contains(t, e.Msg, "version conflict for 'alpha'")

	// a cycle is exit 10
	_, err = a.Install([]string{"ring-a"}, "", nil, false)
	e = requireCode(t, err, exitcode.Conflict)
	assert.Contains(t, e.Msg, "dependency cycle")
}

func TestUpdateSemantics(t *testing.T) {
	a := newTestApp(t)
	repo := writeRepo(t, t.TempDir(), "main", []model.Package{
		{Name: "alpha", Version: "1.0.0"},
		{Name: "alpha", Version: "1.1.0"},
		{Name: "alpha", Version: "2.0.0"},
		{Name: "beta", Version: "1.0.0", Dependencies: map[string]string{"alpha": ">=1.0.0,<2.0.0"}},
	})
	_, err := a.RepoAdd([]string{repo}, "main", false)
	require.NoError(t, err)

	_, err = a.Install([]string{"beta", "alpha"}, "=1.0.0", nil, false)
	requireCode(t, err, exitcode.Usage)
	_, err = a.Install([]string{"beta"}, "", nil, false)
	require.NoError(t, err)

	// beta pins alpha to <2.0.0: update alpha cannot reach 2.0.0
	res, err := a.Update([]string{"alpha"}, nil, false)
	require.NoError(t, err)
	assert.Empty(t, res.Updated)
	assert.Equal(t, []string{"alpha"}, res.UpToDate)

	// a second repository offers 1.2.0 in the allowed range
	extra := writeRepo(t, t.TempDir(), "extra", []model.Package{
		{Name: "alpha", Version: "1.2.0"},
	})
	_, err = a.RepoAdd([]string{extra}, "extra", false)
	require.NoError(t, err)
	res, err = a.Update([]string{"alpha"}, nil, false)
	require.NoError(t, err)
	require.Len(t, res.Updated, 1)
	assert.Equal(t, "alpha", res.Updated[0].Name)
	assert.Equal(t, "1.1.0", res.Updated[0].From)
	assert.Equal(t, "1.2.0", res.Updated[0].To)

	// updating something that is not installed
	_, err = a.Update([]string{"nope"}, nil, false)
	requireCode(t, err, exitcode.NotFound)

	// an installed package no longer offered is a conflict (10)
	_, err = a.Install([]string{"alpha"}, "1.1.0", nil, false)
	require.NoError(t, err) // downgrade pin allowed (no dependents broken: beta needs >=1,<2)
	_, err = a.RepoRemove([]string{"main", "extra"}, false)
	require.NoError(t, err)
	_, err = a.Update(nil, nil, false)
	e := requireCode(t, err, exitcode.Conflict)
	assert.Contains(t, e.Msg, "no compatible version available")
}

func TestSearch(t *testing.T) {
	a := newTestApp(t)
	repo := writeRepo(t, t.TempDir(), "main", []model.Package{
		{Name: "alpha", Version: "1.0.0", Description: "Alpha core"},
		{Name: "alpha", Version: "2.0.0", Description: "Alpha core"},
		{Name: "beta", Version: "1.0.0", Description: "Builds on alpha"},
	})
	_, err := a.RepoAdd([]string{repo}, "main", false)
	require.NoError(t, err)

	entries, err := a.Search("ALPHA", nil)
	require.NoError(t, err)
	require.Len(t, entries, 3)
	// name asc, then version descending
	assert.Equal(t, "alpha", entries[0].Name)
	assert.Equal(t, "2.0.0", entries[0].Version)
	assert.Equal(t, "1.0.0", entries[1].Version)
	assert.Equal(t, "beta", entries[2].Name)

	// scope filter
	_, err = a.Search("alpha", []string{"nosuch"})
	requireCode(t, err, exitcode.NotFound)

	// empty query is a usage error
	_, err = a.Search(" ", nil)
	requireCode(t, err, exitcode.Usage)
}

func TestInfo(t *testing.T) {
	a := newTestApp(t)
	repo := writeRepo(t, t.TempDir(), "main", []model.Package{
		{Name: "alpha", Version: "1.0.0", Description: "Alpha core"},
		{Name: "alpha", Version: "2.0.0", Description: "Alpha core (rewrite)"},
		{Name: "gamma", Version: "1.0.0", Description: "Gamma",
			Dependencies:         map[string]string{"alpha": ">=1.0.0,<2.0.0"},
			OptionalDependencies: map[string]string{"delta": ">=1.0.0"}},
	})
	_, err := a.RepoAdd([]string{repo}, "main", false)
	require.NoError(t, err)

	// available package: newest version
	res, err := a.Info("alpha")
	require.NoError(t, err)
	assert.False(t, res.Installed)
	assert.Equal(t, "2.0.0", res.Version)
	assert.Equal(t, "main", res.Repo)
	assert.Empty(t, res.LatestAvailable)

	// installed package: installed version plus latest available
	_, err = a.Install([]string{"gamma"}, "", nil, false)
	require.NoError(t, err)
	res, err = a.Info("gamma")
	require.NoError(t, err)
	assert.True(t, res.Installed)
	assert.Equal(t, "1.0.0", res.Version)
	assert.Equal(t, []string{"alpha"}, res.Dependencies)
	assert.Equal(t, []string{"delta (not installed)"}, res.Optional)
	res, err = a.Info("alpha")
	require.NoError(t, err)
	assert.True(t, res.Installed)
	assert.Equal(t, "1.0.0", res.Version)
	assert.Equal(t, "2.0.0", res.LatestAvailable)

	// unknown package
	_, err = a.Info("nope")
	requireCode(t, err, exitcode.NotFound)
}

func TestConfigOps(t *testing.T) {
	a := newTestApp(t)

	// well-formed but unset keys print "not set" successfully
	res, err := a.ConfigGet("default_repo")
	require.NoError(t, err)
	assert.Equal(t, "not set", res.Value)
	assert.False(t, res.Set)

	// invalid keys are config errors (13)
	_, err = a.ConfigGet("BAD")
	requireCode(t, err, exitcode.ConfigError)
	_, err = a.ConfigSet("bad key", "x", false)
	requireCode(t, err, exitcode.ConfigError)
	_, err = a.ConfigUnset("1x", false)
	requireCode(t, err, exitcode.ConfigError)

	// defined keys validate their values
	_, err = a.ConfigSet("auto_cascade", "maybe", false)
	requireCode(t, err, exitcode.ConfigError)
	set, err := a.ConfigSet("auto_cascade", "TRUE", false)
	require.NoError(t, err)
	assert.Equal(t, "true", set.Value)
	_, err = a.ConfigSet("default_repo", "bad name", false)
	requireCode(t, err, exitcode.ConfigError)
	_, err = a.ConfigSet("default_repo", "main", false)
	require.NoError(t, err)

	// round trip: unknown keys are preserved
	m, err := a.LoadConfig()
	require.NoError(t, err)
	assert.Equal(t, "true", m["auto_cascade"])
	m["custom_key"] = "hello"
	require.NoError(t, a.SaveConfig(m))
	_, err = a.ConfigSet("auto_cascade", "false", false)
	require.NoError(t, err)
	m, err = a.LoadConfig()
	require.NoError(t, err)
	assert.Equal(t, "hello", m["custom_key"])

	// unset
	un, err := a.ConfigUnset("default_repo", false)
	require.NoError(t, err)
	assert.True(t, un.Removed)
	un, err = a.ConfigUnset("default_repo", false)
	require.NoError(t, err)
	assert.False(t, un.Removed)
}

func TestConfigFileVariants(t *testing.T) {
	a := newTestApp(t)

	// missing file: defaults
	m, err := a.LoadConfig()
	require.NoError(t, err)
	assert.Empty(t, m)

	// empty file: defaults (SPEC Section 3)
	require.NoError(t, os.WriteFile(a.file(store.ConfigFile), nil, 0o644))
	_, err = a.LoadConfig()
	require.NoError(t, err)
	res, err := a.ConfigGet("auto_cascade")
	require.NoError(t, err)
	assert.Equal(t, "not set", res.Value)

	// partially populated file: kept as-is
	require.NoError(t, os.WriteFile(a.file(store.ConfigFile),
		[]byte(`{"auto_cascade":"true","custom_key":"v"}`), 0o644))
	m, err = a.LoadConfig()
	require.NoError(t, err)
	assert.Equal(t, "true", m["auto_cascade"])

	// malformed file: config error (13)
	require.NoError(t, os.WriteFile(a.file(store.ConfigFile), []byte(`{nope`), 0o644))
	_, err = a.LoadConfig()
	requireCode(t, err, exitcode.ConfigError)

	// invalid keys inside a parseable file: config error (13)
	require.NoError(t, os.WriteFile(a.file(store.ConfigFile),
		[]byte(`{"AUTO":"1"}`), 0o644))
	_, err = a.LoadConfig()
	requireCode(t, err, exitcode.ConfigError)
}

func TestMalformedStateFilesAreOperationFailures(t *testing.T) {
	a := newTestApp(t)

	require.NoError(t, os.WriteFile(a.file(store.ReposFile), []byte(`{"broken"`), 0o644))
	_, err := a.RepoList()
	e := requireCode(t, err, exitcode.OperationFailure)
	assert.Contains(t, e.Msg, "repositories.json")

	require.NoError(t, os.WriteFile(a.file(store.InstalledFile), []byte(`[]`), 0o644))
	_, err = a.Install([]string{"alpha"}, "", nil, false)
	requireCode(t, err, exitcode.OperationFailure)
}

func TestDoctor(t *testing.T) {
	// missing data directory: issue without fix, fixed with fix
	a := New(filepath.Join(t.TempDir(), "data"))
	rep, err := a.Doctor(false)
	require.NoError(t, err)
	assert.False(t, rep.Healthy)
	require.Len(t, rep.Issues, 1)
	assert.Contains(t, rep.Issues[0], "data directory")
	rep, err = a.Doctor(true)
	require.NoError(t, err)
	assert.True(t, rep.Healthy)
	assert.DirExists(t, a.DataDir)
	assert.Contains(t, rep.Fixed[0], "created data directory")

	// healthy existing directory
	a = newTestApp(t)
	rep, err = a.Doctor(false)
	require.NoError(t, err)
	assert.True(t, rep.Healthy)
	assert.Empty(t, rep.Issues)

	// malformed config.json is reset to {} by --fix
	require.NoError(t, os.WriteFile(a.file(store.ConfigFile), []byte(`{"broken"`), 0o644))
	rep, err = a.Doctor(false)
	require.NoError(t, err)
	assert.False(t, rep.Healthy)
	rep, err = a.Doctor(true)
	require.NoError(t, err)
	assert.True(t, rep.Healthy)
	b, err := os.ReadFile(a.file(store.ConfigFile))
	require.NoError(t, err)
	assert.Equal(t, "{}\n", string(b))

	// a vanished repository directory is unregistered by --fix
	repo := writeRepo(t, t.TempDir(), "main", []model.Package{alpha()})
	_, err = a.RepoAdd([]string{repo}, "main", false)
	require.NoError(t, err)
	require.NoError(t, os.RemoveAll(repo))
	rep, err = a.Doctor(false)
	require.NoError(t, err)
	assert.False(t, rep.Healthy)
	rep, err = a.Doctor(true)
	require.NoError(t, err)
	assert.True(t, rep.Healthy)
	repos, err := a.LoadRepos()
	require.NoError(t, err)
	assert.NotContains(t, repos, "main")

	// malformed repositories.json is reported but never rewritten
	require.NoError(t, os.WriteFile(a.file(store.ReposFile), []byte(`{"broken"`), 0o644))
	rep, err = a.Doctor(true)
	require.NoError(t, err)
	assert.False(t, rep.Healthy)

	// malformed installed.json is reported but never modified
	require.NoError(t, os.WriteFile(a.file(store.ReposFile), []byte(`{"repositories":{}}`), 0o644))
	require.NoError(t, os.WriteFile(a.file(store.InstalledFile), []byte(`[]`), 0o644))
	rep, err = a.Doctor(true)
	require.NoError(t, err)
	assert.False(t, rep.Healthy)
	b, err = os.ReadFile(a.file(store.InstalledFile))
	require.NoError(t, err)
	assert.Equal(t, "[]", string(b))
}

func TestDoctorInstalledStateChecks(t *testing.T) {
	a := newTestApp(t)

	// valid installed state with a cycle and a missing dependency
	installed := model.InstalledFile{Packages: map[string]model.InstalledEntry{
		"p": {Version: "1.0.0", Repo: "main", Dependencies: map[string]string{"q": "*"},
			OptionalDependencies: map[string]string{}},
		"q": {Version: "1.0.0", Repo: "main", Dependencies: map[string]string{"p": "*"},
			OptionalDependencies: map[string]string{}},
		"x": {Version: "1.0.0", Repo: "main", Dependencies: map[string]string{"missing-dep": "*"},
			OptionalDependencies: map[string]string{}},
	}}
	b, err := json.Marshal(installed)
	require.NoError(t, err)
	require.NoError(t, os.WriteFile(a.file(store.InstalledFile), b, 0o644))

	rep, err := a.Doctor(false)
	require.NoError(t, err)
	assert.False(t, rep.Healthy)
	joined := ""
	for _, i := range rep.Issues {
		joined += i + "\n"
	}
	assert.Contains(t, joined, "references repository 'main' which is not registered")
	assert.Contains(t, joined, "dependency cycle in installed state: p -> q -> p")
	assert.Contains(t, joined, "depends on 'missing-dep' which is not installed")
}
