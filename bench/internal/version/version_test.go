package version

import (
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func mustParse(t *testing.T, s string) Version {
	v, err := Parse(s)
	require.NoError(t, err)
	return v
}

func TestParse(t *testing.T) {
	for _, s := range []string{
		"1.2.3", "0.0.0", "10.20.30",
		"1.2.3-alpha", "1.2.3-alpha.1", "2.0.0-beta.1+build.123", "1.2.3+build.5",
	} {
		_, err := Parse(s)
		require.NoError(t, err, "expected %q to parse", s)
	}
	for _, bad := range []string{
		"", "1.2", "1.2.3.4", "v1.2.3", "a.b.c", "1..2", "^1.2.3",
		" 1.2.3", "1.2.3 ", "1.2.3-beta 1", "версия",
	} {
		_, err := Parse(bad)
		assert.Error(t, err, "expected %q to be rejected", bad)
	}
}

func TestComparePrecedence(t *testing.T) {
	// SPEC 2.2: 1.0.0-alpha < 1.0.0-beta < 1.0.0
	assert.Equal(t, -1, Compare(mustParse(t, "1.0.0-alpha"), mustParse(t, "1.0.0-beta")))
	assert.Equal(t, -1, Compare(mustParse(t, "1.0.0-beta"), mustParse(t, "1.0.0")))
	assert.Equal(t, 1, Compare(mustParse(t, "2.0.0"), mustParse(t, "1.9.9")))
	// build metadata is ignored in precedence
	assert.Equal(t, 0, Compare(mustParse(t, "1.0.0+build.1"), mustParse(t, "1.0.0+other")))
}

func TestParseConstraint(t *testing.T) {
	for _, s := range []string{
		"", "*", "=1.2.3", "==1.2.3", "!=1.2.3", ">=1.2.3", "<=1.2.3",
		">1.2.3", "<1.2.3", "^1.2.3", ">=1.0.0,<2.0.0", ">=1.0.0 <2.0.0",
		">=1.0.0-alpha", "=1.2.3+build.7",
	} {
		_, err := ParseConstraint(s)
		require.NoError(t, err, "expected %q to parse", s)
	}
	for _, bad := range []string{"1.2.3", "~1.2.3", ">=1.2", "=>1.2.3", ">=abc"} {
		_, err := ParseConstraint(bad)
		assert.Error(t, err, "expected %q to be rejected", bad)
	}
}

func TestSatisfies(t *testing.T) {
	cases := []struct {
		c    string
		v    string
		want bool
	}{
		{"*", "0.0.1", true},
		{"", "9.9.9", true},
		{"=1.2.3", "1.2.3", true},
		{"==1.2.3", "1.2.3", true},
		{"=1.2.3", "1.2.4", false},
		{"!=1.2.3", "1.2.4", true},
		{"!=1.2.3", "1.2.3", false},
		{">=1.2.3", "1.2.3", true},
		{">=1.2.3", "2.0.0", true},
		{">=1.2.3", "1.2.2", false},
		{">1.2.3", "1.2.3", false},
		{">1.2.3", "1.3.0", true},
		{"<2.0.0", "1.9.9", true},
		{"<2.0.0", "2.0.0", false},
		{"<=2.0.0", "2.0.0", true},
		{">=1.0.0,<2.0.0", "1.5.0", true},
		{">=1.0.0,<2.0.0", "2.0.0", false},
		{">=1.0.0,<2.0.0", "0.9.0", false},
		{"^1.2.3", "1.2.3", true},
		{"^1.2.3", "1.9.0", true},
		{"^1.2.3", "2.0.0", false},
		{"^1.2.3", "1.2.2", false},
		// pre-release rules (SPEC Section 2.2)
		{">=1.0.0", "1.0.0-alpha", false},
		{">=1.0.0-alpha", "1.0.0", true},
		{">=1.0.0-alpha", "1.0.0-beta", true},
		{"<2.0.0", "2.0.0-beta", false},
		{">=1.0.0-alpha", "1.0.0-rc.1", true},
		// build metadata is ignored
		{"=1.0.0", "1.0.0+build.9", true},
	}
	for _, tc := range cases {
		c, err := ParseConstraint(tc.c)
		require.NoError(t, err)
		assert.Equal(t, tc.want, c.Satisfies(mustParse(t, tc.v)),
			"constraint %q vs version %q", tc.c, tc.v)
	}
}

func TestDisplay(t *testing.T) {
	c, err := ParseConstraint("")
	require.NoError(t, err)
	assert.Equal(t, "*", c.Display())
	c, err = ParseConstraint(">=1.0.0,<2.0.0")
	require.NoError(t, err)
	assert.Equal(t, ">=1.0.0,<2.0.0", c.Display())
	assert.Equal(t, ">=1.0.0,<2.0.0", c.String())
}

func TestExactAndAny(t *testing.T) {
	v := mustParse(t, "1.2.3")
	assert.True(t, Exact(v).Satisfies(v))
	assert.False(t, Exact(v).Satisfies(mustParse(t, "1.2.4")))
	assert.Equal(t, "=1.2.3", Exact(v).Display())
	assert.True(t, Any().Satisfies(mustParse(t, "0.0.1")))
	assert.True(t, Any().Satisfies(mustParse(t, "1.0.0-rc.1")))
}
