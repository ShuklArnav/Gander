package app

import (
	"regexp"
	"strings"

	"example.com/pkg/internal/exitcode"
	"example.com/pkg/internal/model"
)

// configKeyRE validates configuration keys per SPEC Section 5.4.
var configKeyRE = regexp.MustCompile(`^[a-z][a-z0-9_-]*$`)

// ValidConfigKey reports whether key is a well-formed configuration key.
func ValidConfigKey(k string) bool { return configKeyRE.MatchString(k) }

// ConfigGetResult reports the effective value of a configuration key.
type ConfigGetResult struct {
	Key   string `json:"key"`
	Value string `json:"value"`
	Set   bool   `json:"set"`
}

// ConfigSetResult reports what config set did (or would do).
type ConfigSetResult struct {
	Key    string `json:"key"`
	Value  string `json:"value"`
	DryRun bool   `json:"dry_run"`
}

// ConfigUnsetResult reports what config unset did (or would do).
type ConfigUnsetResult struct {
	Key     string `json:"key"`
	Removed bool   `json:"removed"`
	DryRun  bool   `json:"dry_run"`
}

// ConfigGet prints the value of a key, or "not set" (SPEC Section 6.9).
func (a *App) ConfigGet(key string) (*ConfigGetResult, error) {
	if !ValidConfigKey(key) {
		return nil, configKeyError(key)
	}
	m, err := a.LoadConfig()
	if err != nil {
		return nil, err
	}
	if v, ok := m[key]; ok {
		return &ConfigGetResult{Key: key, Value: v, Set: true}, nil
	}
	return &ConfigGetResult{Key: key, Value: "not set", Set: false}, nil
}

// ConfigSet validates and stores a key/value pair. Unknown keys are
// allowed (they round-trip), but keys must match SPEC 5.4 and values of
// the defined keys are validated.
func (a *App) ConfigSet(key, value string, dry bool) (*ConfigSetResult, error) {
	if !ValidConfigKey(key) {
		return nil, configKeyError(key)
	}
	switch key {
	case "auto_cascade":
		switch strings.ToLower(value) {
		case "true":
			value = "true"
		case "false":
			value = "false"
		default:
			return nil, exitcode.Configf("invalid value '%s' for key 'auto_cascade': must be 'true' or 'false'", value)
		}
	case "default_repo":
		if value != "" && !model.ValidName(value) {
			return nil, exitcode.Configf("invalid value '%s' for key 'default_repo': not a valid repository name", value)
		}
	}
	if dry {
		return &ConfigSetResult{Key: key, Value: value, DryRun: true}, nil
	}
	m, err := a.LoadConfig()
	if err != nil {
		return nil, err
	}
	m[key] = value
	if err := a.SaveConfig(m); err != nil {
		return nil, err
	}
	return &ConfigSetResult{Key: key, Value: value}, nil
}

// ConfigUnset removes a key; unsetting a key that is not set is a
// documented no-op.
func (a *App) ConfigUnset(key string, dry bool) (*ConfigUnsetResult, error) {
	if !ValidConfigKey(key) {
		return nil, configKeyError(key)
	}
	m, err := a.LoadConfig()
	if err != nil {
		return nil, err
	}
	_, existed := m[key]
	if dry {
		return &ConfigUnsetResult{Key: key, Removed: existed, DryRun: true}, nil
	}
	delete(m, key)
	if err := a.SaveConfig(m); err != nil {
		return nil, err
	}
	return &ConfigUnsetResult{Key: key, Removed: existed}, nil
}

func configKeyError(key string) *exitcode.Error {
	return exitcode.Configf("invalid configuration key '%s'", key).
		WithHint("keys must match ^[a-z][a-z0-9_-]*$")
}
