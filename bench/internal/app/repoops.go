package app

import (
	"os"
	"path/filepath"
	"sort"

	"example.com/pkg/internal/exitcode"
	"example.com/pkg/internal/model"
	"example.com/pkg/internal/resolver"
)

// RepoInfo describes a registered repository.
type RepoInfo struct {
	Name     string `json:"name"`
	Path     string `json:"path"`
	Packages int    `json:"packages"`
}

// RepoAdd registers one or more local directories as repositories
// (SPEC Section 6.1). All repositories are validated before any are
// added; stored paths are absolute with forward slashes.
func (a *App) RepoAdd(paths []string, name string, dry bool) ([]RepoInfo, error) {
	if len(paths) == 0 {
		return nil, exitcode.Usagef("at least one repository path is required")
	}
	if len(paths) > 1 && name != "" {
		return nil, exitcode.Usagef("--name can only be used when adding a single repository")
	}
	repos, err := a.LoadRepos()
	if err != nil {
		return nil, err
	}
	added := map[string]string{}
	infos := []RepoInfo{}
	for _, p := range paths {
		abs, err := filepath.Abs(p)
		if err != nil {
			return nil, exitcode.Failuref("cannot resolve repository path '%s': %v", p, err)
		}
		abs = filepath.ToSlash(abs)
		st, err := os.Stat(abs)
		if err != nil || !st.IsDir() {
			return nil, exitcode.Failuref("repository path '%s' is not an existing directory", p)
		}
		rname := name
		if rname == "" {
			rname = filepath.Base(abs)
		}
		if !model.ValidName(rname) {
			return nil, exitcode.Usagef("invalid repository name '%s'", rname)
		}
		if _, ok := repos[rname]; ok {
			return nil, exitcode.Failuref("repository '%s' is already registered", rname)
		}
		if _, ok := added[rname]; ok {
			return nil, exitcode.Failuref("duplicate repository name '%s' in the request", rname)
		}
		ix, err := LoadRepoIndex(abs)
		if err != nil {
			return nil, err
		}
		added[rname] = abs
		infos = append(infos, RepoInfo{Name: rname, Path: abs, Packages: len(ix.Packages)})
	}
	sort.Slice(infos, func(i, j int) bool { return infos[i].Name < infos[j].Name })
	if !dry {
		for n, p := range added {
			repos[n] = p
		}
		if err := a.SaveRepos(repos); err != nil {
			return nil, err
		}
	}
	return infos, nil
}

// RepoRemove unregisters repositories by name (SPEC Section 6.2). All
// names must exist, or nothing is removed. The directories are never
// touched.
func (a *App) RepoRemove(names []string, dry bool) ([]RepoInfo, error) {
	repos, err := a.LoadRepos()
	if err != nil {
		return nil, err
	}
	var missing []string
	for _, n := range names {
		if !model.ValidName(n) {
			return nil, exitcode.Usagef("invalid repository name '%s'", n)
		}
		if _, ok := repos[n]; !ok {
			missing = append(missing, "'"+n+"'")
		}
	}
	if len(missing) > 0 {
		return nil, exitcode.NotFoundf("repository not found: %s", joinList(missing))
	}
	removed := []RepoInfo{}
	for _, n := range sortedKeys(repos) {
		if _, ok := repos[n]; ok && contains(names, n) {
			removed = append(removed, RepoInfo{Name: n, Path: repos[n]})
		}
	}
	if !dry {
		for _, n := range names {
			delete(repos, n)
		}
		if err := a.SaveRepos(repos); err != nil {
			return nil, err
		}
	}
	return removed, nil
}

// RepoList returns the registered repositories sorted by name.
func (a *App) RepoList() ([]RepoInfo, error) {
	repos, err := a.LoadRepos()
	if err != nil {
		return nil, err
	}
	infos := []RepoInfo{}
	for _, name := range sortedKeys(repos) {
		info := RepoInfo{Name: name, Path: repos[name]}
		if ix, err := LoadRepoIndex(repos[name]); err == nil {
			info.Packages = len(ix.Packages)
		}
		infos = append(infos, info)
	}
	return infos, nil
}

// effectiveScope resolves the repositories to operate on: explicit --repo
// flags win, then the default_repo configuration key, then all registered
// repositories (SPEC Section 4.4).
func (a *App) effectiveScope(scope []string) ([]string, error) {
	if len(scope) > 0 {
		return scope, nil
	}
	cfg, err := a.LoadConfig()
	if err != nil {
		return nil, err
	}
	if dr := cfg["default_repo"]; dr != "" {
		return []string{dr}, nil
	}
	return nil, nil
}

// catalog builds the union catalog over the given repositories. Unknown
// names are "not found" errors.
func (a *App) catalog(scope []string) (*resolver.Catalog, error) {
	repos, err := a.LoadRepos()
	if err != nil {
		return nil, err
	}
	names := sortedKeys(repos)
	if len(scope) > 0 {
		allowed := map[string]bool{}
		for _, s := range scope {
			if _, ok := repos[s]; !ok {
				return nil, exitcode.NotFoundf("repository '%s' is not registered", s)
			}
			allowed[s] = true
		}
		filtered := make([]string, 0, len(names))
		for _, n := range names {
			if allowed[n] {
				filtered = append(filtered, n)
			}
		}
		names = filtered
	}
	cat := resolver.NewCatalog()
	for _, n := range names {
		ix, err := LoadRepoIndex(repos[n])
		if err != nil {
			return nil, err
		}
		cat.Add(ix.Sorted(), n)
	}
	return cat, nil
}

func contains(list []string, s string) bool {
	for _, x := range list {
		if x == s {
			return true
		}
	}
	return false
}

func joinList(items []string) string {
	out := ""
	for i, s := range items {
		if i > 0 {
			out += ", "
		}
		out += s
	}
	return out
}

// dependencyNames lists the dependency names of an installed entry, sorted.
func dependencyNames(e model.InstalledEntry) []string {
	return sortedKeys(e.Dependencies)
}
