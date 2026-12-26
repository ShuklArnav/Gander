// Package model defines the on-disk data model of pkg per SPEC Section 4
// and the validation rules of SPEC Section 5.
package model

import (
	"encoding/json"
	"fmt"
	"regexp"
	"sort"

	"example.com/pkg/internal/version"
)

// nameRE per SPEC Section 5.1: a Unicode letter or digit first, then up to
// 127 more letters, digits, '.', '-' or '_' (128 characters total).
var nameRE = regexp.MustCompile(`^[\p{L}\p{N}][\p{L}\p{N}._-]{0,127}$`)

var reservedNames = map[string]bool{
	"":      true,
	".":     true,
	"..":    true,
	"pkg":   true,
	"root":  true,
	"admin": true,
}

// ValidName reports whether s is a valid package or repository name
// (SPEC Section 5.1).
func ValidName(s string) bool {
	return nameRE.MatchString(s) && !reservedNames[s]
}

// Package is one concrete package version in a repository index.
type Package struct {
	Name                 string            `json:"name"`
	Version              string            `json:"version"`
	Description          string            `json:"description"`
	Dependencies         map[string]string `json:"dependencies"`
	OptionalDependencies map[string]string `json:"optional-dependencies"`
}

// UnmarshalJSON also accepts the alternative "optional_dependencies" key
// (SPEC Section 4.1).
func (p *Package) UnmarshalJSON(data []byte) error {
	type plain Package
	var raw struct {
		plain
		OptionalSnake map[string]string `json:"optional_dependencies"`
	}
	if err := json.Unmarshal(data, &raw); err != nil {
		return err
	}
	*p = Package(raw.plain)
	if p.OptionalDependencies == nil {
		p.OptionalDependencies = raw.OptionalSnake
	}
	return nil
}

// Validate checks names, versions and all dependency constraints
// (SPEC Sections 4.1 and 5).
func (p Package) Validate() error {
	if !ValidName(p.Name) {
		return fmt.Errorf("invalid package name %q", p.Name)
	}
	if _, err := version.Parse(p.Version); err != nil {
		return fmt.Errorf("package '%s': %v", p.Name, err)
	}
	for dep, constraint := range p.Dependencies {
		if err := validateDep(p.Name, dep, constraint); err != nil {
			return err
		}
	}
	for dep, constraint := range p.OptionalDependencies {
		if err := validateDep(p.Name, dep, constraint); err != nil {
			return err
		}
	}
	return nil
}

func validateDep(pkgName, dep, constraint string) error {
	if !ValidName(dep) {
		return fmt.Errorf("package '%s': invalid dependency name %q", pkgName, dep)
	}
	if _, err := version.ParseConstraint(constraint); err != nil {
		return fmt.Errorf("package '%s': dependency '%s': %v", pkgName, dep, err)
	}
	return nil
}

// Index is a repository's index.json.
type Index struct {
	Packages []Package `json:"packages"`
}

// Validate checks every manifest and rejects duplicate name/version pairs.
func (ix *Index) Validate() error {
	seen := map[string]bool{}
	for _, p := range ix.Packages {
		if err := p.Validate(); err != nil {
			return err
		}
		key := p.Name + "@" + p.Version
		if seen[key] {
			return fmt.Errorf("duplicate package '%s'", key)
		}
		seen[key] = true
	}
	return nil
}

// Sorted returns the packages sorted by name, then ascending version.
func (ix *Index) Sorted() []Package {
	out := append([]Package(nil), ix.Packages...)
	sort.Slice(out, func(i, j int) bool {
		if out[i].Name != out[j].Name {
			return out[i].Name < out[j].Name
		}
		vi, _ := version.Parse(out[i].Version)
		vj, _ := version.Parse(out[j].Version)
		return version.Compare(vi, vj) < 0
	})
	return out
}

// InstalledEntry is one installed package in installed.json (SPEC 4.3).
type InstalledEntry struct {
	Version              string            `json:"version"`
	Repo                 string            `json:"repo"`
	Dependencies         map[string]string `json:"dependencies"`
	OptionalDependencies map[string]string `json:"optional-dependencies"`
}

// InstalledFile is the installed.json document.
type InstalledFile struct {
	Packages map[string]InstalledEntry `json:"packages"`
}

// Validate checks names, versions, repository names and constraints.
func (f *InstalledFile) Validate() error {
	for name, e := range f.Packages {
		if !ValidName(name) {
			return fmt.Errorf("installed.json contains invalid package name %q", name)
		}
		if _, err := version.Parse(e.Version); err != nil {
			return fmt.Errorf("installed package '%s': %v", name, err)
		}
		if !ValidName(e.Repo) {
			return fmt.Errorf("installed package '%s': invalid repository name %q", name, e.Repo)
		}
		for dep, constraint := range e.Dependencies {
			if err := validateDep(name, dep, constraint); err != nil {
				return err
			}
		}
		for dep, constraint := range e.OptionalDependencies {
			if err := validateDep(name, dep, constraint); err != nil {
				return err
			}
		}
	}
	return nil
}

// RepositoriesFile is the repositories.json document (SPEC 4.2).
type RepositoriesFile struct {
	Repositories map[string]string `json:"repositories"`
}

// Validate checks names and paths.
func (f *RepositoriesFile) Validate() error {
	for name, path := range f.Repositories {
		if !ValidName(name) {
			return fmt.Errorf("repositories.json contains invalid repository name %q", name)
		}
		if path == "" {
			return fmt.Errorf("repository '%s' has an empty path", name)
		}
	}
	return nil
}
