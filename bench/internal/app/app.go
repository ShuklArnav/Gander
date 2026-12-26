// Package app implements the pkg operations on top of the local data
// directory. It is pure logic: it returns typed errors and result structs
// and never prints.
package app

import (
	"errors"
	"path/filepath"
	"sort"

	"example.com/pkg/internal/exitcode"
	"example.com/pkg/internal/model"
	"example.com/pkg/internal/resolver"
	"example.com/pkg/internal/version"
)

// App operates on one data directory.
type App struct {
	DataDir string
}

// New returns an App rooted at dataDir.
func New(dataDir string) *App { return &App{DataDir: dataDir} }

// file joins a state-file name with the data directory.
func (a *App) file(name string) string { return filepath.Join(a.DataDir, name) }

func sortedKeys[V any](m map[string]V) []string {
	out := make([]string, 0, len(m))
	for k := range m {
		out = append(out, k)
	}
	sort.Strings(out)
	return out
}

// nonNil returns m, or an empty map when m is nil, so written state files
// always contain their required object fields.
func nonNil(m map[string]string) map[string]string {
	if m == nil {
		return map[string]string{}
	}
	return m
}

// installedConstraints seeds the resolver with the dependency constraints
// of every installed package (SPEC Section 10.3), so new installs and
// updates can never silently break the installed set.
func installedConstraints(m map[string]model.InstalledEntry) map[string][]resolver.ConstraintEntry {
	out := map[string][]resolver.ConstraintEntry{}
	for _, owner := range sortedKeys(m) {
		entry := m[owner]
		via := owner + " " + entry.Version
		for _, dep := range sortedKeys(entry.Dependencies) {
			c, err := version.ParseConstraint(entry.Dependencies[dep])
			if err != nil {
				continue // LoadInstalled rejects invalid constraints already
			}
			out[dep] = appendUniqueEntry(out[dep], resolver.ConstraintEntry{C: c, Via: via})
		}
	}
	return out
}

func appendUniqueEntry(list []resolver.ConstraintEntry, e resolver.ConstraintEntry) []resolver.ConstraintEntry {
	for _, x := range list {
		if x.C.Raw == e.C.Raw && x.Via == e.Via {
			return list
		}
	}
	return append(list, e)
}

// constraintsOf extracts the bare constraints of a constraint-entry list.
func constraintsOf(entries []resolver.ConstraintEntry) []version.Constraint {
	out := make([]version.Constraint, 0, len(entries))
	for _, e := range entries {
		out = append(out, e.C)
	}
	return out
}

// mapInstallErr converts resolver errors to install-time exit codes: a
// missing request is "not found" (3), a missing dependency is 12, a
// version conflict is 11, a cycle is 10.
func mapInstallErr(err error) error {
	return mapResolveErr(err, exitcode.ConflictInstallf)
}

// mapUpdateErr converts resolver errors to update-time exit codes, where
// conflicts use code 10.
func mapUpdateErr(err error) error {
	return mapResolveErr(err, exitcode.Conflictf)
}

func mapResolveErr(err error, conflictFn func(string, ...any) *exitcode.Error) error {
	var missing *resolver.MissingError
	var conflict *resolver.ConflictError
	var cycle *resolver.CycleError
	switch {
	case errors.As(err, &missing):
		if missing.RequiredBy == "" {
			return exitcode.NotFoundf("%v", err).WithHint(
				"add a repository that provides '" + missing.Name + "', then re-run the install")
		}
		return exitcode.MissingDependencyf("%v", err).WithHint(
			"add a repository that provides '" + missing.Name + "', then re-run the install")
	case errors.As(err, &conflict):
		return conflictFn("%v", err).WithHint(
			"the requested packages and the installed set have incompatible requirements; adjust the request or remove conflicting packages first")
	case errors.As(err, &cycle):
		return exitcode.Conflictf("%v", err).WithHint(
			"fix the repository index to break the cycle")
	default:
		return exitcode.Failuref("%v", err)
	}
}
