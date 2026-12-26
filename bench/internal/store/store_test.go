package store

import (
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestWriteAtomicReplacesExisting(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "state.json")
	require.NoError(t, WriteAtomic(path, []byte(`{"a":1}`)))
	require.NoError(t, WriteAtomic(path, []byte(`{"a":2}`)))
	b, err := os.ReadFile(path)
	require.NoError(t, err)
	assert.Equal(t, `{"a":2}`, string(b))
	// no leftover temp files
	entries, err := os.ReadDir(dir)
	require.NoError(t, err)
	require.Len(t, entries, 1)
}

func TestWriteAtomicCreatesMissingDirs(t *testing.T) {
	nested := filepath.Join(t.TempDir(), "a", "b", "state.json")
	require.NoError(t, WriteAtomic(nested, []byte("{}")))
	assert.FileExists(t, nested)
}

func TestWriteJSONAtomicValid(t *testing.T) {
	path := filepath.Join(t.TempDir(), "doc.json")
	require.NoError(t, WriteJSONAtomic(path, map[string]string{"z": "1", "a": "2"}))
	b, err := os.ReadFile(path)
	require.NoError(t, err)
	// sorted keys, 2-space indent, trailing newline
	assert.Equal(t, "{\n  \"a\": \"2\",\n  \"z\": \"1\"\n}\n", string(b))
}

func TestLoadIfPresent(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "doc.json")

	// missing file: not present, no error
	var m map[string]string
	present, err := LoadIfPresent(path, &m)
	require.NoError(t, err)
	assert.False(t, present)

	// empty file: not present (safe defaults, SPEC Section 3)
	require.NoError(t, os.WriteFile(path, nil, 0o644))
	present, err = LoadIfPresent(path, &m)
	require.NoError(t, err)
	assert.False(t, present)

	// valid file: present
	require.NoError(t, os.WriteFile(path, []byte(`{"k":"v"}`), 0o644))
	present, err = LoadIfPresent(path, &m)
	require.NoError(t, err)
	assert.True(t, present)
	assert.Equal(t, "v", m["k"])

	// malformed file: error wrapping ErrMalformed
	require.NoError(t, os.WriteFile(path, []byte(`{"broken"`), 0o644))
	_, err = LoadIfPresent(path, &m)
	require.Error(t, err)
	assert.True(t, errors.Is(err, ErrMalformed))
}

func TestReadJSONMalformedAndEmpty(t *testing.T) {
	path := filepath.Join(t.TempDir(), "bad.json")
	require.NoError(t, os.WriteFile(path, []byte(`{"broken"`), 0o644))
	var m map[string]string
	err := ReadJSON(path, &m)
	require.Error(t, err)
	assert.True(t, errors.Is(err, ErrMalformed))

	require.NoError(t, os.WriteFile(path, nil, 0o644))
	err = ReadJSON(path, &m)
	require.Error(t, err)
	assert.True(t, errors.Is(err, ErrMalformed))

	err = ReadJSON(filepath.Join(t.TempDir(), "nope.json"), &m)
	require.Error(t, err)
	assert.True(t, errors.Is(err, fs.ErrNotExist))
}

func TestResolveDataDir(t *testing.T) {
	t.Setenv("PKG_DATA_DIR", "")
	_, err := ResolveDataDir("")
	require.NoError(t, err)

	assert.Equal(t, filepath.Join("some", "dir"), mustResolve(t, filepath.Join("some", "dir")))

	t.Setenv("PKG_DATA_DIR", filepath.Join("env", "dir"))
	assert.Equal(t, filepath.Join("env", "dir"), mustResolve(t, ""))

	// the flag wins over the environment
	assert.Equal(t, filepath.Join("flag", "dir"), mustResolve(t, filepath.Join("flag", "dir")))
}

func mustResolve(t *testing.T, flag string) string {
	t.Helper()
	p, err := ResolveDataDir(flag)
	require.NoError(t, err)
	return p
}
