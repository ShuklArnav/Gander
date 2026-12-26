// Package cli wires the pkg commands to Cobra. It owns output formatting
// (plain text vs JSON), global flags, suggestions and the exit-code
// mapping per SPEC Sections 7-11.
package cli

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"strings"

	"example.com/pkg/internal/app"
	"example.com/pkg/internal/exitcode"
	"example.com/pkg/internal/store"

	"github.com/spf13/cobra"
	"github.com/spf13/pflag"
)

// AppVersion is reported by --version / -V.
const AppVersion = "1.0.0"

// Global flag names (SPEC Section 7.1).
const (
	flagDataDir = "data-dir"
	flagJSON    = "json"
	flagVerbose = "verbose"
	flagDryRun  = "dry-run"
)

// Env bundles everything a command RunE needs.
type Env struct {
	App     *app.App
	JSON    bool
	Verbose bool
	DryRun  bool
	Out     io.Writer
	Err     io.Writer
}

// printf writes human-readable output; suppressed in JSON mode so stdout
// stays a single JSON document.
func (e *Env) printf(format string, args ...any) {
	if !e.JSON {
		fmt.Fprintf(e.Out, format, args...)
	}
}

// verbosef writes a "[verbose]" diagnostic to stderr (SPEC Section 11.3).
func (e *Env) verbosef(format string, args ...any) {
	if e.Verbose {
		fmt.Fprintf(e.Err, "[verbose] "+format+"\n", args...)
	}
}

// emitJSON writes the result document to stdout: one pretty-printed JSON
// object with 2-space indentation (SPEC Section 11.2).
func (e *Env) emitJSON(v any) error {
	enc := json.NewEncoder(e.Out)
	enc.SetEscapeHTML(false)
	enc.SetIndent("", "  ")
	return enc.Encode(v)
}

// envFrom resolves flags into an Env, failing fast on a malformed config
// file (exit 13) for every command that consumes configuration.
func envFrom(cmd *cobra.Command) (*Env, error) {
	return envFromOpt(cmd, true)
}

// envFromNoConfig is envFrom without the config fail-fast; doctor must be
// able to diagnose (and fix) a malformed config itself.
func envFromNoConfig(cmd *cobra.Command) (*Env, error) {
	return envFromOpt(cmd, false)
}

func envFromOpt(cmd *cobra.Command, checkConfig bool) (*Env, error) {
	jsonFlag, _ := cmd.Flags().GetBool(flagJSON)
	verboseFlag, _ := cmd.Flags().GetBool(flagVerbose)
	dryRun, _ := cmd.Flags().GetBool(flagDryRun)
	dataDirFlag, _ := cmd.Flags().GetString(flagDataDir)

	dir, err := store.ResolveDataDir(dataDirFlag)
	if err != nil {
		return nil, exitcode.Failuref("%v", err)
	}
	e := &Env{
		App:    app.New(dir),
		JSON:   jsonFlag,
		DryRun: dryRun,
		Out:    cmd.OutOrStdout(),
		Err:    cmd.ErrOrStderr(),
	}
	if checkConfig {
		if _, err := e.App.LoadConfig(); err != nil {
			return nil, err
		}
	}
	e.Verbose = verboseFlag
	e.verbosef("data directory: %s", dir)
	return e, nil
}

// NewRoot builds the command tree.
func NewRoot() *cobra.Command {
	root := &cobra.Command{
		Use:   "pkg",
		Short: "A local package-manager simulator",
		Long: `pkg is a local package-manager simulator.

It manages repositories, package indexes, installed-package state and
configuration entirely inside a data directory (override with --data-dir
or PKG_DATA_DIR). It never accesses the network, runs shell commands or
modifies anything outside its data directory.

Commands (aliases):
  repo (repositories)      manage repositories: add, remove (rm), list (ls)
  search (find)           search packages by name or description
  install (add, i)        install packages and their dependencies
  remove (rm, uninstall)  remove installed packages
  update (up)             update installed packages
  info (show)             show package metadata
  config                  manage configuration: get, set, unset
  doctor (health)         diagnose the data directory and repositories`,
		SilenceUsage:      true,
		SilenceErrors:     true,
		CompletionOptions: cobra.CompletionOptions{DisableDefaultCmd: true},
		Args:              rootArgs,
		RunE: func(c *cobra.Command, args []string) error {
			if v, _ := c.Flags().GetBool("version"); v {
				fmt.Fprintf(c.OutOrStdout(), "pkg version %s\n", AppVersion)
				return nil
			}
			return c.Help()
		},
	}
	pf := root.PersistentFlags()
	pf.String(flagDataDir, "", "override the data directory")
	pf.Bool(flagJSON, false, "output JSON to stdout, diagnostics to stderr")
	pf.BoolP(flagVerbose, "v", false, "print diagnostics to stderr")
	pf.Bool(flagDryRun, false, "preview the operation, changing no state")
	// A --version flag of our own keeps Cobra from adding one with the -v
	// shorthand, which --verbose uses.
	root.Flags().BoolP("version", "V", false, "show version")

	root.AddCommand(
		newRepoCmd(),
		newSearchCmd(),
		newInstallCmd(),
		newRemoveCmd(),
		newUpdateCmd(),
		newInfoCmd(),
		newConfigCmd(),
		newDoctorCmd(),
	)
	return root
}

// rootArgs reports unknown top-level commands with suggestions, replacing
// Cobra's default message so the format matches SPEC Section 7.2.
func rootArgs(cmd *cobra.Command, args []string) error {
	if len(args) == 0 {
		return nil
	}
	if cmd.SuggestionsMinimumDistance <= 0 {
		cmd.SuggestionsMinimumDistance = 2
	}
	msg := fmt.Sprintf("unknown command '%s'", args[0])
	for _, s := range cmd.SuggestionsFor(args[0]) {
		msg += fmt.Sprintf("\nDid you mean: %s?", s)
	}
	return exitcode.Usagef("%s", msg)
}

// unknownSubcommandArgs rejects unknown subcommands of a group command.
// Cobra only performs this check for the root command, so group commands
// (repo, config) need it explicitly.
func unknownSubcommandArgs(cmd *cobra.Command, args []string) error {
	if len(args) == 0 {
		return nil
	}
	if cmd.SuggestionsMinimumDistance <= 0 {
		cmd.SuggestionsMinimumDistance = 2
	}
	msg := fmt.Sprintf("unknown command '%s' for '%s'", args[0], cmd.CommandPath())
	for _, s := range cmd.SuggestionsFor(args[0]) {
		msg += fmt.Sprintf("\nDid you mean: %s?", s)
	}
	return exitcode.Usagef("%s", msg)
}

// Argument validators that produce typed usage errors (exit 2).
func exactArgs(n int) cobra.PositionalArgs {
	return func(cmd *cobra.Command, args []string) error {
		if len(args) != n {
			return exitcode.Usagef("accepts %d arg(s), received %d", n, len(args))
		}
		return nil
	}
}

func minimumNArgs(n int) cobra.PositionalArgs {
	return func(cmd *cobra.Command, args []string) error {
		if len(args) < n {
			return exitcode.Usagef("requires at least %d arg(s), received %d", n, len(args))
		}
		return nil
	}
}

func noArgs(cmd *cobra.Command, args []string) error {
	if len(args) > 0 {
		return exitcode.Usagef("unknown command '%s' for '%s'", args[0], cmd.CommandPath())
	}
	return nil
}

func arbitraryArgs(cmd *cobra.Command, args []string) error { return nil }

// Execute runs the CLI with args and returns the process exit code.
func Execute(args []string, stdout, stderr io.Writer) int {
	// Abbreviated commands would be ambiguous; report them instead
	// (SPEC Section 7.2).
	cobra.EnablePrefixMatching = false
	root := NewRoot()
	root.SetOut(stdout)
	root.SetErr(stderr)
	root.SetArgs(args)
	root.SetFlagErrorFunc(func(c *cobra.Command, err error) error {
		msg := err.Error()
		if flag, ok := flagSuggestion(c, msg); ok {
			msg += fmt.Sprintf("\nDid you mean: %s?", flag)
		}
		return exitcode.Usagef("%s", msg)
	})
	jsonMode := detectJSON(args)
	if err := root.Execute(); err != nil {
		return emitError(err, stdout, stderr, jsonMode)
	}
	return exitcode.OK
}

// detectJSON reports whether --json was requested on the command line.
func detectJSON(args []string) bool {
	for _, a := range args {
		switch a {
		case "--json", "--json=true":
			return true
		case "--json=false":
			return false
		}
	}
	return false
}

// emitError maps an error to its exit code and prints it: a JSON error
// object on stdout in JSON mode (SPEC Section 9.3), otherwise a
// "pkg: error:" line (and hint) on stderr.
func emitError(err error, stdout, stderr io.Writer, jsonMode bool) int {
	e := toExitError(err)
	if e.Silent {
		return e.Code
	}
	if jsonMode {
		payload := map[string]any{
			"code":    e.Code,
			"type":    e.Type,
			"message": e.Msg,
		}
		if e.Hint != "" {
			payload["hint"] = e.Hint
		}
		enc := json.NewEncoder(stdout)
		enc.SetEscapeHTML(false)
		enc.SetIndent("", "  ")
		if encErr := enc.Encode(map[string]any{"error": payload}); encErr != nil {
			fmt.Fprintf(stderr, "pkg: error: %s\n", e.Msg)
		}
	} else {
		fmt.Fprintf(stderr, "pkg: error: %s\n", e.Msg)
		if e.Hint != "" {
			fmt.Fprintf(stderr, "hint: %s\n", e.Hint)
		}
		if e.Code == exitcode.Usage {
			fmt.Fprintln(stderr, "Run 'pkg --help' for usage.")
		}
	}
	return e.Code
}

func toExitError(err error) *exitcode.Error {
	var e *exitcode.Error
	if errors.As(err, &e) {
		return e
	}
	msg := err.Error()
	if isCobraUsageMessage(msg) {
		return exitcode.Usagef("%s", msg)
	}
	return exitcode.Failuref("%s", msg)
}

// isCobraUsageMessage recognizes Cobra's built-in parse error messages
// that reach Execute untyped.
func isCobraUsageMessage(msg string) bool {
	for _, prefix := range []string{
		"unknown command",
		"unknown flag",
		"unknown shorthand flag",
		"flag needs an argument",
		"invalid argument",
		"accepts ",
		"requires at least ",
	} {
		if strings.HasPrefix(msg, prefix) {
			return true
		}
	}
	return false
}

// flagSuggestion proposes a similar flag for "unknown flag: --xyz" errors,
// preferring flags of which the typo is a prefix.
func flagSuggestion(c *cobra.Command, msg string) (string, bool) {
	const prefix = "unknown flag: --"
	if !strings.HasPrefix(msg, prefix) {
		return "", false
	}
	name := strings.TrimPrefix(msg, prefix)
	best, bestDist := "", -1
	bestIsPrefix := false
	c.Flags().VisitAll(func(f *pflag.Flag) {
		if f.Name == "help" {
			return
		}
		dist := levenshtein(name, f.Name)
		if dist > 3 {
			return
		}
		isPrefix := strings.HasPrefix(f.Name, name)
		better := bestDist < 0 ||
			(isPrefix && !bestIsPrefix) ||
			(isPrefix == bestIsPrefix && dist < bestDist)
		if better {
			best, bestDist, bestIsPrefix = "--"+f.Name, dist, isPrefix
		}
	})
	if best == "" {
		return "", false
	}
	return best, true
}

// levenshtein computes the edit distance between two strings.
func levenshtein(a, b string) int {
	la, lb := len(a), len(b)
	prev := make([]int, lb+1)
	cur := make([]int, lb+1)
	for j := 0; j <= lb; j++ {
		prev[j] = j
	}
	for i := 1; i <= la; i++ {
		cur[0] = i
		for j := 1; j <= lb; j++ {
			cost := 1
			if a[i-1] == b[j-1] {
				cost = 0
			}
			cur[j] = min3(cur[j-1]+1, prev[j]+1, prev[j-1]+cost)
		}
		prev, cur = cur, prev
	}
	return prev[lb]
}

func min3(a, b, c int) int {
	if b < a {
		a = b
	}
	if c < a {
		a = c
	}
	return a
}
