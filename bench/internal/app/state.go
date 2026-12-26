package app

import (
	"errors"
	"os"
	"path/filepath"

	"example.com/pkg/internal/exitcode"
	"example.com/pkg/internal/model"
	"example.com/pkg/internal/store"
)

const (
	doctorHint    = "run 'pkg doctor' to diagnose it"
	doctorFixHint = "run 'pkg doctor --fix' to repair it"
)

// LoadRepos reads repositories.json. A missing or empty file means "no
// repositories registered" (SPEC Section 3). Malformed or invalid content
// is an operation failure.
func (a *App) LoadRepos() (map[string]string, error) {
	var f model.RepositoriesFile
	present, err := store.LoadIfPresent(a.file(store.ReposFile), &f)
	if err != nil {
		return nil, exitcode.Failuref("repositories.json is malformed: %v; %s", err, doctorHint)
	}
	if !present {
		return map[string]string{}, nil
	}
	if err := f.Validate(); err != nil {
		return nil, exitcode.Failuref("repositories.json is invalid: %v; %s", err, doctorHint)
	}
	return f.Repositories, nil
}

// SaveRepos atomically writes repositories.json.
func (a *App) SaveRepos(m map[string]string) error {
	return a.save(store.ReposFile, model.RepositoriesFile{Repositories: m})
}

// LoadInstalled reads installed.json. A missing or empty file means
// "nothing installed".
func (a *App) LoadInstalled() (map[string]model.InstalledEntry, error) {
	var f model.InstalledFile
	present, err := store.LoadIfPresent(a.file(store.InstalledFile), &f)
	if err != nil {
		return nil, exitcode.Failuref("installed.json is malformed: %v; %s", err, doctorHint)
	}
	if !present {
		return map[string]model.InstalledEntry{}, nil
	}
	if err := f.Validate(); err != nil {
		return nil, exitcode.Failuref("installed.json is invalid: %v; %s", err, doctorHint)
	}
	return f.Packages, nil
}

// SaveInstalled atomically writes installed.json, normalizing nil maps so
// the required object fields are always present.
func (a *App) SaveInstalled(m map[string]model.InstalledEntry) error {
	f := model.InstalledFile{Packages: make(map[string]model.InstalledEntry, len(m))}
	for name, e := range m {
		e.Dependencies = nonNil(e.Dependencies)
		e.OptionalDependencies = nonNil(e.OptionalDependencies)
		f.Packages[name] = e
	}
	return a.save(store.InstalledFile, f)
}

// LoadConfig reads config.json. Missing or empty files yield the defaults;
// malformed files or invalid keys are configuration errors (exit 13).
func (a *App) LoadConfig() (map[string]string, error) {
	var m map[string]string
	present, err := store.LoadIfPresent(a.file(store.ConfigFile), &m)
	if err != nil {
		return nil, exitcode.Configf("config.json is malformed: %v", err).WithHint(doctorFixHint)
	}
	if !present {
		return map[string]string{}, nil
	}
	for k := range m {
		if !ValidConfigKey(k) {
			return nil, exitcode.Configf("config.json contains invalid key '%s'", k).WithHint(doctorFixHint)
		}
	}
	return m, nil
}

// SaveConfig atomically writes config.json.
func (a *App) SaveConfig(m map[string]string) error {
	return a.save(store.ConfigFile, m)
}

func (a *App) save(name string, v any) error {
	if err := store.WriteJSONAtomic(a.file(name), v); err != nil {
		return exitcode.Failuref("cannot write %s: %v", name, err)
	}
	return nil
}

// LoadRepoIndex reads and validates a repository's index.json
// (SPEC Section 4.1).
func LoadRepoIndex(path string) (*model.Index, error) {
	file := filepath.Join(path, store.IndexFile)
	var ix model.Index
	if err := store.ReadJSON(file, &ix); err != nil {
		if errors.Is(err, store.ErrMalformed) || errors.Is(err, os.ErrNotExist) {
			if _, statErr := os.Stat(file); statErr != nil {
				return nil, exitcode.Failuref("repository '%s' has no index.json at '%s'", path, file)
			}
			return nil, exitcode.Failuref("repository index '%s' is invalid: %v", file, err)
		}
		return nil, exitcode.Failuref("cannot read repository index '%s': %v", file, err)
	}
	if err := ix.Validate(); err != nil {
		return nil, exitcode.Failuref("repository index '%s' is invalid: %v", file, err)
	}
	return &ix, nil
}
