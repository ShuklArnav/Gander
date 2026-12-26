// Package resolver indexes repository packages and computes install plans
// per SPEC Section 10: greedy, newest-first, no backtracking, repositories
// searched in sorted name order, cycles detected as hard errors.
package resolver

import (
	"fmt"
	"sort"
	"strings"

	"example.com/pkg/internal/model"
	"example.com/pkg/internal/version"
)

// Entry is a package together with the repository that provides it.
type Entry struct {
	Package    model.Package
	Repository string
}

// Name returns the package name.
func (e Entry) Name() string { return e.Package.Name }

// Version returns the package version string.
func (e Entry) Version() string { return e.Package.Version }

// Catalog indexes packages across all configured repositories. For a
// package provided by several repositories, each (name, version) pair
// appears once and belongs to the alphabetically first repository
// providing it.
type Catalog struct {
	byName map[string][]Entry
}

// NewCatalog returns an empty catalog.
func NewCatalog() *Catalog { return &Catalog{byName: map[string][]Entry{}} }

// Add inserts the packages of one repository.
func (c *Catalog) Add(pkgs []model.Package, repo string) {
	for _, p := range pkgs {
		list := c.byName[p.Name]
		if i := findVersion(list, p.Version); i >= 0 {
			if repo < list[i].Repository {
				list[i].Repository = repo
			}
			continue
		}
		c.byName[p.Name] = append(list, Entry{Package: p, Repository: repo})
	}
}

func findVersion(list []Entry, ver string) int {
	for i := range list {
		if list[i].Version() == ver {
			return i
		}
	}
	return -1
}

// Get returns the entries for name, sorted by ascending version.
func (c *Catalog) Get(name string) []Entry {
	out := append([]Entry(nil), c.byName[name]...)
	sort.Slice(out, func(i, j int) bool {
		vi, _ := version.Parse(out[i].Version())
		vj, _ := version.Parse(out[j].Version())
		return version.Compare(vi, vj) < 0
	})
	return out
}

// Find returns the entry for an exact (name, version), or nil.
func (c *Catalog) Find(name, ver string) *Entry {
	for i := range c.byName[name] {
		if c.byName[name][i].Version() == ver {
			e := c.byName[name][i]
			return &e
		}
	}
	return nil
}

// Has reports whether the catalog contains any version of name.
func (c *Catalog) Has(name string) bool {
	_, ok := c.byName[name]
	return ok
}

// Names returns all package names, sorted.
func (c *Catalog) Names() []string {
	out := make([]string, 0, len(c.byName))
	for n := range c.byName {
		out = append(out, n)
	}
	sort.Strings(out)
	return out
}

// MissingError reports a package that is not available in any repository.
type MissingError struct {
	Name, RequiredBy string // RequiredBy is "" for command-line requests
}

func (e *MissingError) Error() string {
	if e.RequiredBy == "" {
		return fmt.Sprintf("package '%s' was not found in any repository", e.Name)
	}
	return fmt.Sprintf("dependency '%s' (required by %s) was not found in any repository", e.Name, e.RequiredBy)
}

// ConflictError reports that no single version satisfies the accumulated
// constraints, or that a later constraint conflicts with an earlier greedy
// selection.
type ConflictError struct {
	Name        string
	Constraints []string
	Available   []string
}

func (e *ConflictError) Error() string {
	return fmt.Sprintf("version conflict for '%s': %s; available versions: %s",
		e.Name, strings.Join(e.Constraints, ", "), strings.Join(e.Available, ", "))
}

// CycleError reports a dependency cycle.
type CycleError struct{ Chain []string }

func (e *CycleError) Error() string {
	return "dependency cycle detected: " + strings.Join(e.Chain, " -> ")
}

// ConstraintEntry pairs a constraint with its origin for error messages.
type ConstraintEntry struct {
	C   version.Constraint
	Via string // "" = the command line, otherwise "<package> <version>"
}

func (ce ConstraintEntry) String() string {
	if ce.Via == "" {
		return fmt.Sprintf("%s (required by command line)", ce.C.Display())
	}
	return fmt.Sprintf("%s (required by %s)", ce.C.Display(), ce.Via)
}

// Request asks for one package with an additional constraint.
type Request struct {
	Name string
	C    version.Constraint
}

// Action is one resolved package in the plan (SPEC Section 6.5).
type Action struct {
	Kind    string `json:"action"` // install, upgrade, downgrade, keep
	Name    string `json:"name"`
	Version string `json:"version"`
	From    string `json:"from,omitempty"` // previous installed version
	Repo    string `json:"repo,omitempty"`
}

// OptionalDep reports an optional dependency of a plan package and whether
// an installed package satisfies it (SPEC Section 10.4).
type OptionalDep struct {
	Owner      string `json:"package"`
	Name       string `json:"name"`
	Constraint string `json:"constraint"`
	Satisfied  bool   `json:"satisfied"`
}

// Plan is the outcome of a successful resolution.
type Plan struct {
	// Actions are the plan entries sorted by package name.
	Actions []Action
	// Optional lists the optional dependencies of every plan package,
	// sorted by owner then dependency name.
	Optional []OptionalDep
}

// Resolve computes an install plan. seeds carries pre-existing constraints
// (typically from installed packages) so a resolution can never silently
// break the installed set. The walk is greedy with no backtracking
// (SPEC Section 10.1): a constraint that conflicts with an earlier
// selection is a hard error.
func Resolve(cat *Catalog, installed map[string]model.InstalledEntry, requests []Request, seeds map[string][]ConstraintEntry) (*Plan, error) {
	cons := map[string][]ConstraintEntry{}
	for n, es := range seeds {
		cons[n] = append([]ConstraintEntry(nil), es...)
	}
	actions := map[string]Action{}
	var optional []OptionalDep

	var walk func(name, via string, c version.Constraint, chain []string) error
	walk = func(name, via string, c version.Constraint, chain []string) error {
		for _, n := range chain {
			if n == name {
				return &CycleError{Chain: append(append([]string(nil), chain...), name)}
			}
		}
		addConstraint(cons, name, c, via)
		cs := cons[name]

		// A package settled earlier in this resolution: the greedy
		// selection stands; a conflicting new constraint is a hard error.
		if act, ok := actions[name]; ok {
			v, err := version.Parse(act.Version)
			if err != nil {
				return err
			}
			if allSatisfy(cs, v) {
				return nil
			}
			return &ConflictError{
				Name:        name,
				Constraints: renderEntries(cs),
				Available:   versionsDesc(cat.Get(name)),
			}
		}

		// Installed at a satisfying version: keep it as-is.
		if inst, ok := installed[name]; ok {
			v, err := version.Parse(inst.Version)
			if err != nil {
				return fmt.Errorf("installed package '%s' has invalid version '%s'", name, inst.Version)
			}
			if allSatisfy(cs, v) {
				actions[name] = Action{Kind: "keep", Name: name, Version: inst.Version, Repo: inst.Repo}
				collectOptional(&optional, name, inst.OptionalDependencies, installed)
				return nil
			}
			// Installed but unsatisfying: replace with the newest
			// satisfying candidate (upgrade or downgrade). A vanished
			// package or an unsatisfiable constraint is a hard error.
			entries := cat.Get(name)
			best := bestSatisfying(entries, cs)
			if best == nil {
				return &ConflictError{
					Name:        name,
					Constraints: renderEntries(cs),
					Available:   versionsDesc(entries),
				}
			}
			recordAction(best, inst, actions)
			collectOptional(&optional, name, best.Package.OptionalDependencies, installed)
		} else {
			// Not installed: select the newest satisfying candidate.
			entries := cat.Get(name)
			if len(entries) == 0 {
				return &MissingError{Name: name, RequiredBy: via}
			}
			best := bestSatisfying(entries, cs)
			if best == nil {
				return &ConflictError{
					Name:        name,
					Constraints: renderEntries(cs),
					Available:   versionsDesc(entries),
				}
			}
			recordAction(best, model.InstalledEntry{}, actions)
			collectOptional(&optional, name, best.Package.OptionalDependencies, installed)
		}

		// Recurse into the selected entry's dependencies in sorted order.
		best := cat.Find(name, actions[name].Version)
		if best == nil {
			return fmt.Errorf("internal: selected %s %s disappeared", name, actions[name].Version)
		}
		via = best.Name() + " " + best.Version()
		for _, dep := range sortedKeys(best.Package.Dependencies) {
			dc, err := version.ParseConstraint(best.Package.Dependencies[dep])
			if err != nil {
				return err // index validation makes this unreachable
			}
			if err := walk(dep, via, dc, append(chain, name)); err != nil {
				return err
			}
		}
		return nil
	}

	sorted := append([]Request(nil), requests...)
	sort.Slice(sorted, func(i, j int) bool { return sorted[i].Name < sorted[j].Name })
	for _, r := range sorted {
		if err := walk(r.Name, "", r.C, nil); err != nil {
			return nil, err
		}
	}

	plan := &Plan{Actions: make([]Action, 0, len(actions)), Optional: optional}
	for _, name := range sortedKeys(actions) {
		plan.Actions = append(plan.Actions, actions[name])
	}
	sort.Slice(plan.Optional, func(i, j int) bool {
		if plan.Optional[i].Owner != plan.Optional[j].Owner {
			return plan.Optional[i].Owner < plan.Optional[j].Owner
		}
		return plan.Optional[i].Name < plan.Optional[j].Name
	})
	return plan, nil
}

// recordAction stores the chosen entry as an install/upgrade/downgrade
// action, labelled by comparing against the currently installed version.
func recordAction(best *Entry, inst model.InstalledEntry, actions map[string]Action) {
	act := Action{Kind: "install", Name: best.Name(), Version: best.Version(), Repo: best.Repository}
	if inst.Version != "" {
		iv, err := version.Parse(inst.Version)
		v, err2 := version.Parse(best.Version())
		if err == nil && err2 == nil {
			act.From = inst.Version
			switch version.Compare(v, iv) {
			case 1:
				act.Kind = "upgrade"
			case -1:
				act.Kind = "downgrade"
			default:
				act.Kind = "keep" // same version re-selected
			}
		}
	}
	actions[best.Name()] = act
}

// BestSatisfying returns the newest entry (of entries sorted ascending)
// satisfying all constraints, or nil.
func BestSatisfying(entries []Entry, cs []version.Constraint) *Entry {
	for i := len(entries) - 1; i >= 0; i-- {
		v, err := version.Parse(entries[i].Version())
		if err != nil {
			continue
		}
		if allSatisfyConstraints(cs, v) {
			e := entries[i]
			return &e
		}
	}
	return nil
}

func bestSatisfying(entries []Entry, cs []ConstraintEntry) *Entry {
	for i := len(entries) - 1; i >= 0; i-- {
		v, err := version.Parse(entries[i].Version())
		if err != nil {
			continue
		}
		if allSatisfy(cs, v) {
			e := entries[i]
			return &e
		}
	}
	return nil
}

func allSatisfy(cs []ConstraintEntry, v version.Version) bool {
	for _, ce := range cs {
		if !ce.C.Satisfies(v) {
			return false
		}
	}
	return true
}

func allSatisfyConstraints(cs []version.Constraint, v version.Version) bool {
	for _, c := range cs {
		if !c.Satisfies(v) {
			return false
		}
	}
	return true
}

func addConstraint(cons map[string][]ConstraintEntry, name string, c version.Constraint, via string) {
	for _, existing := range cons[name] {
		if existing.C.Raw == c.Raw && existing.Via == via {
			return
		}
	}
	cons[name] = append(cons[name], ConstraintEntry{C: c, Via: via})
}

func collectOptional(out *[]OptionalDep, owner string, optional map[string]string, installed map[string]model.InstalledEntry) {
	for _, name := range sortedKeys(optional) {
		c, err := version.ParseConstraint(optional[name])
		if err != nil {
			continue
		}
		satisfied := false
		if inst, ok := installed[name]; ok {
			if v, err := version.Parse(inst.Version); err == nil {
				satisfied = c.Satisfies(v)
			}
		}
		*out = append(*out, OptionalDep{Owner: owner, Name: name, Constraint: c.Display(), Satisfied: satisfied})
	}
}

func renderEntries(cs []ConstraintEntry) []string {
	out := make([]string, 0, len(cs))
	for _, ce := range cs {
		out = append(out, ce.String())
	}
	return out
}

// versionsDesc lists version strings newest first (SPEC Section 12).
func versionsDesc(entries []Entry) []string {
	out := make([]string, 0, len(entries))
	for i := len(entries) - 1; i >= 0; i-- {
		out = append(out, entries[i].Version())
	}
	return out
}

func sortedKeys[V any](m map[string]V) []string {
	out := make([]string, 0, len(m))
	for k := range m {
		out = append(out, k)
	}
	sort.Strings(out)
	return out
}
