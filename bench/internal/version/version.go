// Package version implements SemVer 2.0.0 version parsing, ordering and
// version constraints per SPEC Sections 2 and 5.
package version

import (
	"fmt"
	"regexp"
	"strings"

	"github.com/blang/semver/v4"
)

const (
	maxVersionLen    = 256
	maxConstraintLen = 512
)

var asciiRE = regexp.MustCompile(`^[\x21-\x7E]+$`)

// Version is a parsed semantic version.
type Version = semver.Version

// Parse parses a SemVer 2.0.0 version string such as "1.2.3",
// "1.2.3-alpha" or "2.0.0-beta.1+build.123". A "v" prefix is not allowed
// and only ASCII is accepted (SPEC Sections 2.1 and 5.2).
func Parse(s string) (Version, error) {
	if s == "" || len(s) > maxVersionLen || !asciiRE.MatchString(s) {
		return Version{}, fmt.Errorf("invalid version %q: expected MAJOR.MINOR.PATCH[-prerelease][+build]", s)
	}
	v, err := semver.Parse(s)
	if err != nil {
		return Version{}, fmt.Errorf("invalid version %q: expected MAJOR.MINOR.PATCH[-prerelease][+build]", s)
	}
	return v, nil
}

// Compare orders two versions per SemVer precedence; build metadata is
// ignored.
func Compare(a, b Version) int { return a.Compare(b) }

// Op is a constraint operator.
type Op int

const (
	OpAny Op = iota // *
	OpEQ            // = or ==
	OpNE            // !=
	OpGT            // >
	OpGE            // >=
	OpLT            // <
	OpLE            // <=
)

// Comparator is one operator/version pair.
type Comparator struct {
	Op  Op
	Ver Version
}

// Constraint is a list of comparators that a version must satisfy
// simultaneously (SPEC Section 2.2).
type Constraint struct {
	Raw string
	Ops []Comparator
}

// Any returns the universal constraint.
func Any() Constraint { return Constraint{Raw: "*"} }

// Exact returns a constraint matching exactly v.
func Exact(v Version) Constraint {
	return Constraint{Raw: "=" + v.String(), Ops: []Comparator{{Op: OpEQ, Ver: v}}}
}

// ParseConstraint parses a constraint string: "" or "*" means any version;
// otherwise a comma- or space-separated list of "op version" comparators.
// The caret form "^X.Y.Z" (used by the spec's own examples) is accepted and
// means ">=X.Y.Z and <(X+1).0.0".
func ParseConstraint(s string) (Constraint, error) {
	if len(s) > maxConstraintLen {
		return Constraint{}, fmt.Errorf("invalid constraint %q: longer than %d characters", s, maxConstraintLen)
	}
	raw := s
	parts := splitParts(s)
	if len(parts) == 0 {
		return Constraint{Raw: "*"}, nil
	}
	ops := make([]Comparator, 0, len(parts))
	for _, part := range parts {
		if part == "*" {
			continue // universal comparator, always satisfied
		}
		cmp, rest, caret, err := parseOperator(part)
		if err != nil {
			return Constraint{}, fmt.Errorf("invalid constraint %q: %v", s, err)
		}
		pv, err := Parse(rest)
		if err != nil {
			return Constraint{}, fmt.Errorf("invalid constraint %q: %v", s, err)
		}
		if caret {
			upper := Version{Major: pv.Major + 1}
			ops = append(ops, Comparator{Op: OpGE, Ver: pv}, Comparator{Op: OpLT, Ver: upper})
		} else {
			cmp.Ver = pv
			ops = append(ops, cmp)
		}
	}
	return Constraint{Raw: displayRaw(raw), Ops: ops}, nil
}

// displayRaw normalizes the empty constraint to "*".
func displayRaw(raw string) string {
	if raw == "" {
		return "*"
	}
	return raw
}

func splitParts(s string) []string {
	var parts []string
	for _, segment := range strings.Split(s, ",") {
		parts = append(parts, strings.Fields(segment)...)
	}
	return parts
}

func parseOperator(part string) (cmp Comparator, rest string, caret bool, err error) {
	switch {
	case strings.HasPrefix(part, ">="):
		return Comparator{Op: OpGE}, part[2:], false, nil
	case strings.HasPrefix(part, "<="):
		return Comparator{Op: OpLE}, part[2:], false, nil
	case strings.HasPrefix(part, "!="):
		return Comparator{Op: OpNE}, part[2:], false, nil
	case strings.HasPrefix(part, "=="):
		return Comparator{Op: OpEQ}, part[2:], false, nil
	case strings.HasPrefix(part, ">"):
		return Comparator{Op: OpGT}, part[1:], false, nil
	case strings.HasPrefix(part, "<"):
		return Comparator{Op: OpLT}, part[1:], false, nil
	case strings.HasPrefix(part, "="):
		return Comparator{Op: OpEQ}, part[1:], false, nil
	case strings.HasPrefix(part, "^"):
		return Comparator{Op: OpGE}, part[1:], true, nil
	default:
		return Comparator{}, "", false, fmt.Errorf("missing operator before %q (use e.g. '=%s')", part, part)
	}
}

// Satisfies reports whether v satisfies every comparator.
func (c Constraint) Satisfies(v Version) bool {
	for _, cmp := range c.Ops {
		if !satisfiesComparator(cmp, v) {
			return false
		}
	}
	return true
}

func satisfiesComparator(cmp Comparator, v Version) bool {
	switch cmp.Op {
	case OpAny:
		return true
	case OpEQ:
		return v.Compare(cmp.Ver) == 0
	case OpNE:
		return v.Compare(cmp.Ver) != 0
	case OpGT:
		return prereleaseAllowed(cmp.Ver, v) && v.Compare(cmp.Ver) > 0
	case OpGE:
		return prereleaseAllowed(cmp.Ver, v) && v.Compare(cmp.Ver) >= 0
	case OpLT:
		return prereleaseAllowed(cmp.Ver, v) && v.Compare(cmp.Ver) < 0
	case OpLE:
		return prereleaseAllowed(cmp.Ver, v) && v.Compare(cmp.Ver) <= 0
	}
	return false
}

// prereleaseAllowed implements SPEC Section 2.2: a version with a
// pre-release part only satisfies an ordering comparator whose own version
// also carries a pre-release part. So ">=1.0.0" does not match
// "1.0.0-alpha", but ">=1.0.0-alpha" does match "1.0.0".
func prereleaseAllowed(cmpVer, v Version) bool {
	if len(v.Pre) == 0 {
		return true
	}
	return len(cmpVer.Pre) > 0
}

// Display returns the constraint as written ("" becomes "*").
func (c Constraint) Display() string { return displayRaw(c.Raw) }

// String implements Stringer.
func (c Constraint) String() string { return c.Display() }
