package app

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"sort"
	"strings"

	"example.com/pkg/internal/model"
	"example.com/pkg/internal/store"
	"example.com/pkg/internal/version"
)

// DoctorReport is the outcome of doctor (SPEC Section 6.10).
type DoctorReport struct {
	Healthy bool     `json:"healthy"`
	Issues  []string `json:"issues"`
	Fixed   []string `json:"fixed"`
}

// Doctor diagnoses the data directory, configuration, repositories and
// installed state, in the order defined by SPEC Section 6.10. With fix it
// applies only conservative repairs: it creates the data directory, resets
// a malformed config.json to {} and unregisters repositories whose
// directory or index.json is missing or invalid. It never modifies
// installed.json and never deletes any file outside the data directory.
func (a *App) Doctor(fix bool) (*DoctorReport, error) {
	rep := &DoctorReport{Issues: []string{}, Fixed: []string{}}
	issue := func(format string, args ...any) {
		rep.Issues = append(rep.Issues, fmt.Sprintf(format, args...))
	}
	fixed := func(format string, args ...any) {
		rep.Fixed = append(rep.Fixed, fmt.Sprintf(format, args...))
	}

	// Check 1: data directory exists.
	if st, err := os.Stat(a.DataDir); err != nil || !st.IsDir() {
		if fix {
			if err := os.MkdirAll(a.DataDir, 0o755); err != nil {
				issue("cannot create data directory '%s': %v", a.DataDir, err)
			} else {
				fixed("created data directory '%s'", a.DataDir)
			}
		} else {
			issue("data directory '%s' does not exist", a.DataDir)
		}
	}

	// Checks 2+3: config.json valid JSON and valid configuration.
	a.doctorConfig(rep, issue, fixed, fix)

	// Check 2: repositories.json valid JSON; checks 4+5: every registered
	// repository has an existing directory and a valid index.json with
	// valid package manifests.
	repos := a.doctorRepos(rep, issue, fixed, fix)

	// Checks 2+6+7+8: installed.json and the installed state.
	a.doctorInstalled(rep, issue, repos)

	rep.Healthy = len(rep.Issues) == 0
	return rep, nil
}

func (a *App) doctorConfig(rep *DoctorReport, issue func(string, ...any), fixed func(string, ...any), fix bool) {
	raw, err := os.ReadFile(a.file(store.ConfigFile))
	switch {
	case errors.Is(err, fs.ErrNotExist):
		// absent file: defaults, fine
	case err != nil:
		issue("cannot read config.json: %v", err)
	case len(bytes.TrimSpace(raw)) == 0:
		// empty file: defaults, fine
	default:
		var m map[string]string
		if err := json.Unmarshal(raw, &m); err != nil {
			if !fix {
				issue("config.json is not valid JSON")
				break
			}
			if werr := store.WriteJSONAtomic(a.file(store.ConfigFile), map[string]string{}); werr != nil {
				issue("cannot reset config.json: %v", werr)
			} else {
				fixed("reset malformed config.json to {}")
			}
			break
		}
		// invalid keys are issues; they are not reset automatically
		var invalid []string
		for k := range m {
			if !ValidConfigKey(k) {
				invalid = append(invalid, k)
			}
		}
		sort.Strings(invalid)
		for _, k := range invalid {
			issue("config.json contains invalid key '%s'", k)
		}
	}
}

// doctorRepos checks repositories.json and each repository; with fix it
// unregisters repositories whose directory or index.json is missing or
// invalid. It returns the valid repositories (name -> path), or nil when
// the registry itself is unreadable.
func (a *App) doctorRepos(rep *DoctorReport, issue func(string, ...any), fixed func(string, ...any), fix bool) map[string]string {
	raw, err := os.ReadFile(a.file(store.ReposFile))
	if errors.Is(err, fs.ErrNotExist) || (err == nil && len(bytes.TrimSpace(raw)) == 0) {
		return map[string]string{} // nothing registered: fine
	}
	if err != nil {
		issue("cannot read repositories.json: %v", err)
		return nil
	}
	var f model.RepositoriesFile
	if err := json.Unmarshal(raw, &f); err != nil {
		// A malformed registry is reported but never rewritten by --fix;
		// SPEC Section 6.10 sanctions unregistering entries only.
		issue("repositories.json is not valid JSON")
		return nil
	}
	if err := f.Validate(); err != nil {
		issue("repositories.json is invalid: %v", err)
		return nil
	}
	repos := f.Repositories
	original := len(repos)

	// Check 4: directory exists and index.json is valid JSON.
	type survived struct {
		name string
		ix   *model.Index
	}
	var ok []survived
	for _, name := range sortedKeys(repos) {
		if st, err := os.Stat(repos[name]); err != nil || !st.IsDir() {
			if fix {
				delete(repos, name)
				fixed("unregistered repository '%s' (directory is missing)", name)
			} else {
				issue("repository '%s' directory '%s' does not exist", name, repos[name])
			}
			continue
		}
		index, err := readIndexRaw(repos[name])
		if err != nil {
			if fix {
				delete(repos, name)
				fixed("unregistered repository '%s' (index.json is missing or empty)", name)
			} else {
				issue("repository '%s' has an unreadable index.json: %v", name, err)
			}
			continue
		}
		var ix model.Index
		if err := json.Unmarshal(index, &ix); err != nil {
			if fix {
				delete(repos, name)
				fixed("unregistered repository '%s' (index.json is not valid JSON)", name)
			} else {
				issue("repository '%s' index.json is not valid JSON", name)
			}
			continue
		}
		ok = append(ok, survived{name: name, ix: &ix})
	}
	// Check 5: package manifests valid.
	valid := map[string]string{}
	for _, s := range ok {
		if err := s.ix.Validate(); err != nil {
			if fix {
				delete(repos, s.name)
				fixed("unregistered repository '%s' (invalid package manifest)", s.name)
			} else {
				issue("repository '%s' has an invalid package manifest: %v", s.name, err)
			}
			continue
		}
		valid[s.name] = repos[s.name]
	}
	if fix && len(repos) != original {
		if err := a.SaveRepos(repos); err != nil {
			issue("cannot write repositories.json: %v", err)
		}
	}
	return valid
}

func readIndexRaw(repoPath string) ([]byte, error) {
	b, err := os.ReadFile(filepath.Join(repoPath, store.IndexFile))
	if err != nil {
		return nil, err
	}
	if len(bytes.TrimSpace(b)) == 0 {
		return nil, errors.New("index.json is empty")
	}
	return b, nil
}

func (a *App) doctorInstalled(rep *DoctorReport, issue func(string, ...any), validRepos map[string]string) {
	raw, err := os.ReadFile(a.file(store.InstalledFile))
	if errors.Is(err, fs.ErrNotExist) || (err == nil && len(bytes.TrimSpace(raw)) == 0) {
		return // nothing installed: fine
	}
	if err != nil {
		issue("cannot read installed.json: %v", err)
		return
	}
	var f model.InstalledFile
	if err := json.Unmarshal(raw, &f); err != nil {
		issue("installed.json is not valid JSON")
		return
	}
	if err := f.Validate(); err != nil {
		issue("installed.json is invalid: %v", err)
		return
	}
	installed := f.Packages

	// Check 6: installed packages reference valid repositories.
	for _, name := range sortedKeys(installed) {
		repo := installed[name].Repo
		if _, ok := validRepos[repo]; !ok {
			issue("installed package '%s' references repository '%s' which is not registered or not valid", name, repo)
		}
	}
	// Check 7: no dependency cycles.
	if chain := findCycle(installed); len(chain) > 0 {
		issue("dependency cycle in installed state: %s", strings.Join(chain, " -> "))
	}
	// Check 8: all installed dependencies are themselves installed (and
	// satisfy the recorded constraints).
	for _, name := range sortedKeys(installed) {
		entry := installed[name]
		for _, dep := range sortedKeys(entry.Dependencies) {
			de, ok := installed[dep]
			if !ok {
				issue("installed package '%s' depends on '%s' which is not installed", name, dep)
				continue
			}
			c, err := version.ParseConstraint(entry.Dependencies[dep])
			if err != nil {
				issue("installed package '%s' has an invalid constraint for '%s'", name, dep)
				continue
			}
			dv, err := version.Parse(de.Version)
			if err == nil && !c.Satisfies(dv) {
				issue("installed package '%s' requires '%s' with constraint '%s' but '%s' is installed",
					name, dep, c.Display(), de.Version)
			}
		}
	}
}

// findCycle returns a dependency cycle among installed packages, or nil.
func findCycle(installed map[string]model.InstalledEntry) []string {
	const (
		white = 0
		gray  = 1
		black = 2
	)
	color := map[string]int{}
	var stack []string
	var dfs func(n string) []string
	dfs = func(n string) []string {
		color[n] = gray
		stack = append(stack, n)
		for _, d := range sortedKeys(installed[n].Dependencies) {
			switch color[d] {
			case gray:
				i := 0
				for j, s := range stack {
					if s == d {
						i = j
						break
					}
				}
				return append(append([]string(nil), stack[i:]...), d)
			case white:
				if c := dfs(d); c != nil {
					return c
				}
			}
		}
		stack = stack[:len(stack)-1]
		color[n] = black
		return nil
	}
	for _, n := range sortedKeys(installed) {
		if color[n] == white {
			if c := dfs(n); c != nil {
				return c
			}
		}
	}
	return nil
}
