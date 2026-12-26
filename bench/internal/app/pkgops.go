package app

import (
	"sort"
	"strings"

	"example.com/pkg/internal/exitcode"
	"example.com/pkg/internal/model"
	"example.com/pkg/internal/resolver"
	"example.com/pkg/internal/version"
)

// SearchEntry is one search hit.
type SearchEntry struct {
	Name        string `json:"name"`
	Version     string `json:"version"`
	Description string `json:"description"`
	Repo        string `json:"repo"`
}

// Search matches the query (case-insensitive substring) against package
// names and descriptions (SPEC Section 6.4). Results are sorted by package
// name, then by version newest first.
func (a *App) Search(query string, scope []string) ([]SearchEntry, error) {
	if strings.TrimSpace(query) == "" {
		return nil, exitcode.Usagef("search query must not be empty")
	}
	eff, err := a.effectiveScope(scope)
	if err != nil {
		return nil, err
	}
	cat, err := a.catalog(eff)
	if err != nil {
		return nil, err
	}
	q := strings.ToLower(query)
	entries := []SearchEntry{}
	for _, name := range cat.Names() {
		list := cat.Get(name)                 // ascending
		for i := len(list) - 1; i >= 0; i-- { // newest first
			e := list[i]
			blob := strings.ToLower(e.Name() + " " + e.Package.Description)
			if strings.Contains(blob, q) {
				entries = append(entries, SearchEntry{
					Name:        e.Name(),
					Version:     e.Version(),
					Description: e.Package.Description,
					Repo:        e.Repository,
				})
			}
		}
	}
	return entries, nil
}

// InstallResult reports what install did (or would do).
type InstallResult struct {
	Actions  []resolver.Action      `json:"actions"`
	Optional []resolver.OptionalDep `json:"optional_dependencies"`
}

// Changed reports whether the plan modifies any state.
func (r *InstallResult) Changed() bool {
	for _, act := range r.Actions {
		if act.Kind != "keep" {
			return true
		}
	}
	return false
}

// Install resolves and installs the named packages (SPEC Section 6.5).
// Version pinning is only valid for a single package. Dry runs change
// nothing; real runs write installed.json atomically and all-or-nothing.
func (a *App) Install(names []string, ver string, scope []string, dry bool) (*InstallResult, error) {
	unique, err := validateNames(names)
	if err != nil {
		return nil, err
	}
	if len(unique) > 1 && ver != "" {
		return nil, exitcode.Usagef("--version can only be used when installing a single package")
	}
	c := version.Any()
	if ver != "" {
		v, err := version.Parse(ver)
		if err != nil {
			return nil, exitcode.Usagef("invalid --version '%s': %v", ver, err)
		}
		c = version.Exact(v)
	}
	installed, err := a.LoadInstalled()
	if err != nil {
		return nil, err
	}
	eff, err := a.effectiveScope(scope)
	if err != nil {
		return nil, err
	}
	cat, err := a.catalog(eff)
	if err != nil {
		return nil, err
	}

	requests := make([]resolver.Request, 0, len(unique))
	for _, n := range unique {
		requests = append(requests, resolver.Request{Name: n, C: c})
	}
	plan, err := resolver.Resolve(cat, installed, requests, installedConstraints(installed))
	if err != nil {
		return nil, mapInstallErr(err)
	}

	if !dry && planChangesState(plan.Actions) {
		applyPlan(installed, cat, plan.Actions)
		if err := a.SaveInstalled(installed); err != nil {
			return nil, err
		}
	}
	return &InstallResult{Actions: plan.Actions, Optional: plan.Optional}, nil
}

// RemovedPkg reports one removed package.
type RemovedPkg struct {
	Name    string `json:"name"`
	Version string `json:"version"`
}

// RemoveResult reports what remove did (or would do).
type RemoveResult struct {
	Cascade bool         `json:"cascade"`
	Removed []RemovedPkg `json:"removed"`
}

// Remove uninstalls packages (SPEC Section 6.6). Without cascade it fails
// when installed dependents exist; the auto_cascade configuration behaves
// as --cascade. All-or-nothing.
func (a *App) Remove(names []string, cascade bool, dry bool) (*RemoveResult, error) {
	unique, err := validateNames(names)
	if err != nil {
		return nil, err
	}
	installed, err := a.LoadInstalled()
	if err != nil {
		return nil, err
	}
	// All names must be installed before anything is touched.
	for _, n := range unique {
		if _, ok := installed[n]; !ok {
			return nil, exitcode.NotFoundf("package '%s' is not installed", n)
		}
	}
	if !cascade {
		cfg, err := a.LoadConfig()
		if err != nil {
			return nil, err
		}
		if cfg["auto_cascade"] == "true" {
			cascade = true
		}
	}

	targets := map[string]bool{}
	for _, n := range unique {
		targets[n] = true
	}
	if !cascade {
		var blocked []string
		for _, owner := range sortedKeys(installed) {
			if targets[owner] {
				continue
			}
			for _, dep := range dependencyNames(installed[owner]) {
				if targets[dep] {
					blocked = appendUnique(blocked, "'"+owner+"'")
					break
				}
			}
		}
		if len(blocked) > 0 {
			var namesQuoted []string
			for _, n := range unique {
				namesQuoted = append(namesQuoted, "'"+n+"'")
			}
			return nil, exitcode.Conflictf("cannot remove %s: required by installed package(s) %s",
				joinList(namesQuoted), joinList(blocked)).
				WithHint("re-run with --cascade to remove them as well")
		}
	} else {
		for changed := true; changed; {
			changed = false
			for _, owner := range sortedKeys(installed) {
				if targets[owner] {
					continue
				}
				for _, dep := range dependencyNames(installed[owner]) {
					if targets[dep] {
						targets[owner] = true
						changed = true
						break
					}
				}
			}
		}
	}

	res := &RemoveResult{Cascade: cascade, Removed: []RemovedPkg{}}
	for _, n := range sortedKeys(installed) {
		if targets[n] {
			res.Removed = append(res.Removed, RemovedPkg{Name: n, Version: installed[n].Version})
		}
	}
	if !dry {
		for n := range targets {
			delete(installed, n)
		}
		if err := a.SaveInstalled(installed); err != nil {
			return nil, err
		}
	}
	return res, nil
}

// UpdateAction reports one version change made by update.
type UpdateAction struct {
	Name string `json:"name"`
	From string `json:"from"`
	To   string `json:"to"`
	Repo string `json:"repo,omitempty"`
}

// UpdateResult reports what update did (or would do).
type UpdateResult struct {
	Updated  []UpdateAction `json:"updated"`
	UpToDate []string       `json:"up_to_date"`
}

// Update upgrades installed packages to the newest version satisfying the
// constraints of their installed dependents (SPEC Section 6.7). Never
// downgrades. All-or-nothing.
func (a *App) Update(names []string, scope []string, dry bool) (*UpdateResult, error) {
	installed, err := a.LoadInstalled()
	if err != nil {
		return nil, err
	}
	var targets []string
	if len(names) == 0 {
		targets = sortedKeys(installed)
	} else {
		targets, err = validateNames(names)
		if err != nil {
			return nil, err
		}
		for _, n := range targets {
			if _, ok := installed[n]; !ok {
				return nil, exitcode.NotFoundf("package '%s' is not installed", n)
			}
		}
	}
	res := &UpdateResult{Updated: []UpdateAction{}, UpToDate: []string{}}
	if len(targets) == 0 {
		return res, nil
	}
	eff, err := a.effectiveScope(scope)
	if err != nil {
		return nil, err
	}
	cat, err := a.catalog(eff)
	if err != nil {
		return nil, err
	}
	seeds := installedConstraints(installed)

	requests := []resolver.Request{}
	for _, n := range targets {
		entries := cat.Get(n)
		dependents := seeds[n]
		best := resolver.BestSatisfying(entries, constraintsOf(dependents))
		if best == nil {
			if len(dependents) == 0 {
				return nil, exitcode.Conflictf("no compatible version available for '%s'", n).
					WithHint("the package is not offered by any configured repository")
			}
			return nil, exitcode.Conflictf("no compatible version available for '%s' (constraints: %s)",
				n, joinList(renderConstraintEntries(dependents))).
				WithHint("installed packages constrain this package; remove or update them first")
		}
		bestV, _ := version.Parse(best.Version())
		instV, _ := version.Parse(installed[n].Version)
		if version.Compare(bestV, instV) <= 0 {
			res.UpToDate = append(res.UpToDate, n)
			continue
		}
		requests = append(requests, resolver.Request{Name: n, C: version.Exact(bestV)})
	}

	if len(requests) > 0 {
		plan, err := resolver.Resolve(cat, installed, requests, seeds)
		if err != nil {
			return nil, mapUpdateErr(err)
		}
		for _, act := range plan.Actions {
			if act.Kind == "keep" {
				continue
			}
			res.Updated = append(res.Updated, UpdateAction{
				Name: act.Name, From: act.From, To: act.Version, Repo: act.Repo,
			})
		}
		if !dry && planChangesState(plan.Actions) {
			applyPlan(installed, cat, plan.Actions)
			if err := a.SaveInstalled(installed); err != nil {
				return nil, err
			}
		}
	}
	return res, nil
}

// renderConstraintEntries renders constraint entries for messages.
func renderConstraintEntries(entries []resolver.ConstraintEntry) []string {
	out := make([]string, 0, len(entries))
	for _, e := range entries {
		out = append(out, e.String())
	}
	return out
}

// planChangesState reports whether any action modifies installed state.
func planChangesState(actions []resolver.Action) bool {
	for _, act := range actions {
		if act.Kind != "keep" {
			return true
		}
	}
	return false
}

// applyPlan writes the plan's non-keep actions into the installed map.
func applyPlan(installed map[string]model.InstalledEntry, cat *resolver.Catalog, actions []resolver.Action) {
	for _, act := range actions {
		if act.Kind == "keep" {
			continue
		}
		e := cat.Find(act.Name, act.Version)
		if e == nil {
			continue
		}
		installed[act.Name] = model.InstalledEntry{
			Version:              act.Version,
			Repo:                 act.Repo,
			Dependencies:         nonNil(e.Package.Dependencies),
			OptionalDependencies: nonNil(e.Package.OptionalDependencies),
		}
	}
}

// InfoResult is the payload of info (SPEC Section 6.8).
type InfoResult struct {
	Name            string   `json:"name"`
	Version         string   `json:"version"`
	Repo            string   `json:"repo"`
	Description     string   `json:"description"`
	Installed       bool     `json:"installed"`
	LatestAvailable string   `json:"latest_available,omitempty"`
	Dependencies    []string `json:"dependencies"`
	Optional        []string `json:"optional_dependencies"`
}

// Info shows metadata for a package, installed or available.
func (a *App) Info(name string) (*InfoResult, error) {
	if !model.ValidName(name) {
		return nil, exitcode.Usagef("invalid package name '%s'", name)
	}
	installed, err := a.LoadInstalled()
	if err != nil {
		return nil, err
	}
	cat, err := a.catalog(nil)
	if err != nil {
		return nil, err
	}
	entries := cat.Get(name)
	inst, isInstalled := installed[name]
	if len(entries) == 0 && !isInstalled {
		return nil, exitcode.NotFoundf("package '%s' was not found in any repository and is not installed", name).
			WithHint("search for the package by name, or register a repository that provides it")
	}

	res := &InfoResult{Name: name, Dependencies: []string{}, Optional: []string{}}
	var deps map[string]string
	var optional map[string]string
	if isInstalled {
		res.Installed = true
		res.Version = inst.Version
		res.Repo = inst.Repo
		if e := cat.Find(name, inst.Version); e != nil {
			res.Description = e.Package.Description
		}
		if len(entries) > 0 {
			latest := entries[len(entries)-1].Version()
			if latest != inst.Version {
				res.LatestAvailable = latest
			}
		}
		deps = inst.Dependencies
		optional = inst.OptionalDependencies
	} else {
		e := entries[len(entries)-1] // newest
		res.Installed = false
		res.Version = e.Version()
		res.Repo = e.Repository
		res.Description = e.Package.Description
		deps = e.Package.Dependencies
		optional = e.Package.OptionalDependencies
	}

	for _, dep := range sortedKeys(deps) {
		res.Dependencies = append(res.Dependencies, dep)
	}
	for _, dep := range sortedKeys(optional) {
		c, err := version.ParseConstraint(optional[dep])
		if err != nil {
			continue
		}
		status := "not installed"
		if inst, ok := installed[dep]; ok {
			if v, err := version.Parse(inst.Version); err == nil && c.Satisfies(v) {
				status = "installed"
			}
		}
		res.Optional = append(res.Optional, dep+" ("+status+")")
	}
	return res, nil
}

// validateNames trims the argument list to valid, deduplicated, sorted names.
func validateNames(names []string) ([]string, error) {
	seen := map[string]bool{}
	out := []string{}
	for _, n := range names {
		if !model.ValidName(n) {
			return nil, exitcode.Usagef("invalid package name '%s'", n)
		}
		if !seen[n] {
			seen[n] = true
			out = append(out, n)
		}
	}
	if len(out) == 0 {
		return nil, exitcode.Usagef("at least one package name is required")
	}
	sort.Strings(out)
	return out, nil
}

func appendUnique(list []string, s string) []string {
	for _, x := range list {
		if x == s {
			return list
		}
	}
	return append(list, s)
}
