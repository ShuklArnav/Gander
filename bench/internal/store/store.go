// Package store handles the pkg data directory: locating it, and reading
// and atomically writing the JSON state files inside it.
//
// The data directory is resolved in this order (SPEC Section 3):
//
//  1. the --data-dir flag
//  2. the PKG_DATA_DIR environment variable
//  3. $HOME/.pkg (Windows: %USERPROFILE%\.pkg)
package store

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
)

// Names of the state files inside the data directory.
const (
	ConfigFile    = "config.json"
	ReposFile     = "repositories.json"
	InstalledFile = "installed.json"
	IndexFile     = "index.json"
)

// ErrMalformed wraps JSON decoding failures so callers can distinguish a
// malformed file from a missing one.
var ErrMalformed = errors.New("malformed data file")

// DefaultDataDir returns the default data directory: $PKG_DATA_DIR if set,
// otherwise $HOME/.pkg.
func DefaultDataDir() (string, error) {
	if d := os.Getenv("PKG_DATA_DIR"); d != "" {
		return filepath.Clean(d), nil
	}
	home, err := os.UserHomeDir()
	if err != nil {
		return "", fmt.Errorf("cannot determine home directory: %v", err)
	}
	return filepath.Join(home, ".pkg"), nil
}

// ResolveDataDir resolves the data directory from an optional --data-dir
// flag value, falling back to the default resolution rules.
func ResolveDataDir(flagValue string) (string, error) {
	if flagValue != "" {
		return filepath.Clean(flagValue), nil
	}
	return DefaultDataDir()
}

// WriteAtomic writes data to path via a temporary file in the same
// directory followed by a rename, so an interrupted write never leaves a
// half-written file behind (SPEC Section 13.2). Files are created with
// mode 0644.
func WriteAtomic(path string, data []byte) error {
	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	tmp, err := os.CreateTemp(dir, "."+filepath.Base(path)+".tmp.")
	if err != nil {
		return err
	}
	name := tmp.Name()
	if _, err := tmp.Write(data); err != nil {
		tmp.Close()
		os.Remove(name)
		return err
	}
	if err := tmp.Chmod(0o644); err != nil {
		tmp.Close()
		os.Remove(name)
		return err
	}
	if err := tmp.Sync(); err != nil {
		tmp.Close()
		os.Remove(name)
		return err
	}
	if err := tmp.Close(); err != nil {
		os.Remove(name)
		return err
	}
	if err := os.Rename(name, path); err != nil {
		os.Remove(name)
		return err
	}
	return nil
}

// WriteJSONAtomic marshals v to pretty-printed JSON (2-space indent, Unix
// line endings) and writes it atomically.
func WriteJSONAtomic(path string, v any) error {
	b, err := json.MarshalIndent(v, "", "  ")
	if err != nil {
		return err
	}
	return WriteAtomic(path, append(b, '\n'))
}

// LoadIfPresent reads and decodes a JSON state file. A missing or empty
// file is "not present" (safe defaults, SPEC Section 3). A non-empty file
// that is not valid JSON yields an error wrapping ErrMalformed.
func LoadIfPresent(path string, v any) (bool, error) {
	b, err := os.ReadFile(path)
	if errors.Is(err, fs.ErrNotExist) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	if len(bytes.TrimSpace(b)) == 0 {
		return false, nil
	}
	if err := json.Unmarshal(b, v); err != nil {
		return false, fmt.Errorf("%w: %s: %v", ErrMalformed, filepath.Base(path), err)
	}
	return true, nil
}

// ReadJSON decodes a JSON file strictly: empty content is an error. Used
// for repository index files, which must be valid.
func ReadJSON(path string, v any) error {
	b, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	if len(bytes.TrimSpace(b)) == 0 {
		return fmt.Errorf("%w: %s: empty file", ErrMalformed, filepath.Base(path))
	}
	if err := json.Unmarshal(b, v); err != nil {
		return fmt.Errorf("%w: %s: %v", ErrMalformed, filepath.Base(path), err)
	}
	return nil
}
