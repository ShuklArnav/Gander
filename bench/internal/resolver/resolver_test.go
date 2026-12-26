package resolver

import (
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"example.com/pkg/internal/model"
	"example.com/pkg/internal/version"
)

func pkg(name, ver string, deps map[string]string) model.Package {
	return model.Package{Name: name, Version: ver, Dependencies: deps}
}

func cat(packages ...model.Package) *Catalog {
	c := NewCatalog()
	c.Add(packages, "repo-a")
	return c
}

func actionByName(t *testing.T, plan *Plan, name string) Action {
	t.Helper()
	for _, a := range plan.Actions {
		if a.Name == name {
			return a
		}
	}
	t.Fatalf("no action for %q in plan %+v", name, plan.Actions)
	return Action{}
}

func TestResolveSimpleChain(t *testing.T) {
	c := cat(
		pkg("app", "1.0.0", map[string]string{"lib": ">=1.0.0"}),
		pkg("lib", "1.2.0", nil),
		pkg("lib", "1.4.0", nil),
	)
	plan, err := Resolve(c, map[string]model.InstalledEntry{}, []Request{{Name: "app"}}, nil)
	require.NoError(t, err)
	require.Len(t, plan.Actions, 2)
	assert.Equal(t, "app", plan.Actions[0].Name)
	assert.Equal(t, "install", plan.Actions[0].Kind)
	assert.Equal(t, "lib", plan.Actions[1].Name)
	assert.Equal(t, "1.4.0", plan.Actions[1].Version) // newest satisfying
}

func TestResolveKeepsSatisfyingInstalled(t *testing.T) {
	c := cat(
		pkg("app", "1.0.0", map[string]string{"lib": ">=1.0.0,<2.0.0"}),
		pkg("lib", "1.2.0", nil),
		pkg("lib", "2.0.0", nil),
	)
	installed := map[string]model.InstalledEntry{
		"lib": {Version: "1.2.0", Repo: "repo-a"},
	}
	plan, err := Resolve(c, installed, []Request{{Name: "app"}}, nil)
	require.NoError(t, err)
	assert.Equal(t, "keep", actionByName(t, plan, "lib").Kind)
	assert.Equal(t, "1.2.0", actionByName(t, plan, "lib").Version)
}

func TestResolveUpgradesUnsatisfyingInstalled(t *testing.T) {
	c := cat(
		pkg("app", "1.0.0", map[string]string{"lib": ">=2.0.0"}),
		pkg("lib", "1.0.0", nil),
		pkg("lib", "2.1.0", nil),
	)
	installed := map[string]model.InstalledEntry{
		"lib": {Version: "1.0.0", Repo: "repo-a"},
	}
	plan, err := Resolve(c, installed, []Request{{Name: "app"}}, nil)
	require.NoError(t, err)
	act := actionByName(t, plan, "lib")
	assert.Equal(t, "upgrade", act.Kind)
	assert.Equal(t, "1.0.0", act.From)
	assert.Equal(t, "2.1.0", act.Version)
}

func TestResolveMissingRequestAndDependency(t *testing.T) {
	c := cat(pkg("alpha", "1.0.0", nil))
	_, err := Resolve(c, map[string]model.InstalledEntry{}, []Request{{Name: "nope"}}, nil)
	var missing *MissingError
	require.ErrorAs(t, err, &missing)
	assert.Equal(t, "nope", missing.Name)
	assert.Equal(t, "", missing.RequiredBy)

	c2 := cat(pkg("wants-ghost", "1.0.0", map[string]string{"ghost": ">=1.0.0"}))
	_, err = Resolve(c2, map[string]model.InstalledEntry{}, []Request{{Name: "wants-ghost"}}, nil)
	require.ErrorAs(t, err, &missing)
	assert.Equal(t, "ghost", missing.Name)
	assert.Equal(t, "wants-ghost 1.0.0", missing.RequiredBy)
}

func TestResolveConflictIsHardError(t *testing.T) {
	// Greedy, no backtracking: clash-a selects x 1.x, then clash-b's
	// >=2.0.0 conflicts with the earlier selection.
	c := cat(
		pkg("clash-a", "1.0.0", map[string]string{"x": ">=1.0.0,<2.0.0"}),
		pkg("clash-b", "1.0.0", map[string]string{"x": ">=2.0.0"}),
		pkg("x", "1.0.0", nil),
		pkg("x", "2.0.0", nil),
	)
	_, err := Resolve(c, map[string]model.InstalledEntry{}, []Request{{Name: "clash-a"}, {Name: "clash-b"}}, nil)
	var conflict *ConflictError
	require.ErrorAs(t, err, &conflict)
	assert.Equal(t, "x", conflict.Name)
	assert.Contains(t, err.Error(), ">=1.0.0,<2.0.0 (required by clash-a 1.0.0)")
	assert.Contains(t, err.Error(), ">=2.0.0 (required by clash-b 1.0.0)")
	assert.Contains(t, err.Error(), "available versions: 2.0.0, 1.0.0")
}

func TestResolveNoBacktracking(t *testing.T) {
	// x 1.0.0 would satisfy both, but greedy selection picked 2.0.0 for a
	// first; b's pin then conflicts: a hard error per SPEC Section 10.1.
	c := cat(
		pkg("a", "1.0.0", map[string]string{"x": "*"}),
		pkg("b", "1.0.0", map[string]string{"x": "=1.0.0"}),
		pkg("x", "1.0.0", nil),
		pkg("x", "2.0.0", nil),
	)
	_, err := Resolve(c, map[string]model.InstalledEntry{}, []Request{{Name: "a"}, {Name: "b"}}, nil)
	var conflict *ConflictError
	require.ErrorAs(t, err, &conflict)
}

func TestResolveCycle(t *testing.T) {
	c := cat(
		pkg("ring-a", "1.0.0", map[string]string{"ring-b": "*"}),
		pkg("ring-b", "1.0.0", map[string]string{"ring-a": "*"}),
	)
	_, err := Resolve(c, map[string]model.InstalledEntry{}, []Request{{Name: "ring-a"}}, nil)
	var cycle *CycleError
	require.ErrorAs(t, err, &cycle)
	assert.Contains(t, err.Error(), "dependency cycle detected: ring-a -> ring-b -> ring-a")
}

func TestResolveSeedsBlockBreakingInstalled(t *testing.T) {
	// The installed "keeper" depends on x >=1,<2; pinning x to 2.0.0 must
	// fail rather than silently breaking keeper.
	c := cat(
		pkg("x", "1.0.0", nil),
		pkg("x", "2.0.0", nil),
	)
	installed := map[string]model.InstalledEntry{
		"keeper": {Version: "1.0.0", Repo: "repo-a", Dependencies: map[string]string{"x": ">=1.0.0,<2.0.0"}},
	}
	seeds := map[string][]ConstraintEntry{
		"x": {{C: mustConstraint(t, ">=1.0.0,<2.0.0"), Via: "keeper 1.0.0"}},
	}
	_, err := Resolve(c, installed, []Request{{Name: "x", C: mustConstraint(t, "=2.0.0")}}, seeds)
	var conflict *ConflictError
	require.ErrorAs(t, err, &conflict)
}

func TestResolveOptionalReportedNeverInstalled(t *testing.T) {
	c := NewCatalog()
	c.Add([]model.Package{
		{Name: "gamma", Version: "1.0.0",
			Dependencies:         map[string]string{"delta": ">=1.0.0"},
			OptionalDependencies: map[string]string{"extra": ">=1.0.0", "ghost": ">=1.0.0"}},
		{Name: "delta", Version: "1.2.0"},
	}, "r")
	plan, err := Resolve(c, map[string]model.InstalledEntry{}, []Request{{Name: "gamma"}}, nil)
	require.NoError(t, err)
	require.Len(t, plan.Actions, 2) // delta installed, extra/ghost not
	assert.Equal(t, "delta", plan.Actions[0].Name)
	require.Len(t, plan.Optional, 2)
	assert.Equal(t, "extra", plan.Optional[0].Name)
	assert.False(t, plan.Optional[0].Satisfied)
	assert.Equal(t, "ghost", plan.Optional[1].Name)
	assert.False(t, plan.Optional[1].Satisfied)
}

func TestResolveOptionalSatisfied(t *testing.T) {
	c := NewCatalog()
	c.Add([]model.Package{
		{Name: "gamma", Version: "1.0.0", OptionalDependencies: map[string]string{"delta": ">=1.0.0"}},
		{Name: "delta", Version: "1.2.0"},
	}, "r")
	installed := map[string]model.InstalledEntry{
		"delta": {Version: "1.2.0", Repo: "r"},
	}
	plan, err := Resolve(c, installed, []Request{{Name: "gamma"}}, nil)
	require.NoError(t, err)
	require.Len(t, plan.Optional, 1)
	assert.True(t, plan.Optional[0].Satisfied)
}

func TestResolvePrereleaseNewest(t *testing.T) {
	c := cat(
		pkg("x", "1.0.0", nil),
		pkg("x", "2.0.0-beta.1", nil),
		pkg("x", "2.0.0", nil),
	)
	plan, err := Resolve(c, map[string]model.InstalledEntry{}, []Request{{Name: "x"}}, nil)
	require.NoError(t, err)
	assert.Equal(t, "2.0.0", actionByName(t, plan, "x").Version)

	// a plain >= comparator excludes the prerelease
	c2 := cat(pkg("x", "1.0.0", nil), pkg("x", "2.0.0-beta.1", nil))
	plan, err = Resolve(c2, map[string]model.InstalledEntry{},
		[]Request{{Name: "x", C: mustConstraint(t, ">=1.0.0")}}, nil)
	require.NoError(t, err)
	assert.Equal(t, "1.0.0", actionByName(t, plan, "x").Version)

	// but * (universal match) includes it
	plan, err = Resolve(c2, map[string]model.InstalledEntry{}, []Request{{Name: "x"}}, nil)
	require.NoError(t, err)
	assert.Equal(t, "2.0.0-beta.1", actionByName(t, plan, "x").Version)
}

func TestResolveDeterministic(t *testing.T) {
	c := cat(
		pkg("a", "1.0.0", map[string]string{"c": ">=1.0.0", "b": ">=1.0.0"}),
		pkg("b", "1.0.0", nil),
		pkg("c", "1.0.0", nil),
	)
	p1, err := Resolve(c, map[string]model.InstalledEntry{}, []Request{{Name: "a"}}, nil)
	require.NoError(t, err)
	p2, err := Resolve(c, map[string]model.InstalledEntry{}, []Request{{Name: "a"}}, nil)
	require.NoError(t, err)
	assert.Equal(t, p1.Actions, p2.Actions)
	assert.Equal(t, []string{"a", "b", "c"}, names(p1.Actions))
}

func TestCatalogDedupAlphabeticalRepoWins(t *testing.T) {
	c := NewCatalog()
	c.Add([]model.Package{{Name: "x", Version: "1.0.0"}}, "zeta-repo")
	c.Add([]model.Package{{Name: "x", Version: "1.0.0"}}, "alpha-repo")
	entries := c.Get("x")
	require.Len(t, entries, 1)
	assert.Equal(t, "alpha-repo", entries[0].Repository)
}

func mustConstraint(t *testing.T, s string) version.Constraint {
	t.Helper()
	c, err := version.ParseConstraint(s)
	require.NoError(t, err)
	return c
}

func names(actions []Action) []string {
	out := make([]string, len(actions))
	for i, a := range actions {
		out[i] = a.Name
	}
	return out
}
