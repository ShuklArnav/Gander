// Package exitcode defines the exit codes of the pkg CLI (SPEC Section 8)
// and the single error type that carries them.
package exitcode

import "fmt"

const (
	OK                = 0  // Success
	Usage             = 2  // Invalid command/option/argument, bad CLI usage
	NotFound          = 3  // Package/repository/config key not found
	Conflict          = 10 // Unsatisfiable constraints, dependency cycles, remove blocked
	ConflictInstall   = 11 // Version conflict during install
	MissingDependency = 12 // Required dependency not available in any repository
	ConfigError       = 13 // Invalid configuration key/value or malformed config file
	OperationFailure  = 20 // Malformed data, I/O errors, doctor findings
)

// Error type strings per SPEC Section 9.1.
const (
	TypeUsage             = "usage"
	TypeNotFound          = "not_found"
	TypeConflict          = "conflict"
	TypeMissingDependency = "missing_dependency"
	TypeConfig            = "config_error"
	TypeOperation         = "operation_failure"
)

// Error carries the documented exit code, error type, message and hint.
type Error struct {
	Code   int
	Type   string
	Msg    string
	Hint   string
	Silent bool // commands that already produced their full output
}

func (e *Error) Error() string { return e.Msg }

// WithHint attaches a resolution hint and returns the error.
func (e *Error) WithHint(hint string) *Error {
	e.Hint = hint
	return e
}

func newErr(code int, typ, format string, args ...any) *Error {
	return &Error{Code: code, Type: typ, Msg: fmt.Sprintf(format, args...)}
}

// Usagef returns a usage error (exit 2).
func Usagef(format string, args ...any) *Error { return newErr(Usage, TypeUsage, format, args...) }

// NotFoundf returns a not-found error (exit 3).
func NotFoundf(format string, args ...any) *Error {
	return newErr(NotFound, TypeNotFound, format, args...)
}

// Conflictf returns a conflict error (exit 10).
func Conflictf(format string, args ...any) *Error {
	return newErr(Conflict, TypeConflict, format, args...)
}

// ConflictInstallf returns an install version-conflict error (exit 11).
func ConflictInstallf(format string, args ...any) *Error {
	return newErr(ConflictInstall, TypeConflict, format, args...)
}

// MissingDependencyf returns a missing-dependency error (exit 12).
func MissingDependencyf(format string, args ...any) *Error {
	return newErr(MissingDependency, TypeMissingDependency, format, args...)
}

// Configf returns a configuration error (exit 13).
func Configf(format string, args ...any) *Error {
	return newErr(ConfigError, TypeConfig, format, args...)
}

// Failuref returns an operation-failure error (exit 20).
func Failuref(format string, args ...any) *Error {
	return newErr(OperationFailure, TypeOperation, format, args...)
}

// Silent wraps a bare exit code for a command that has already produced its
// complete output (including --json mode) and must not emit an error.
func Silent(code int) *Error { return &Error{Code: code, Silent: true} }
