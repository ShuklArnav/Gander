package cli

import (
	"example.com/pkg/internal/exitcode"

	"github.com/spf13/cobra"
)

func newDoctorCmd() *cobra.Command {
	cmd := &cobra.Command{
		Use:     "doctor",
		Aliases: []string{"health"},
		Short:   "Diagnose the data directory, repositories and installed state",
		Long: `Diagnose the data directory, configuration, repositories and installed
state, in this order:

  1. data directory exists
  2. all state files are valid JSON (or missing/empty)
  3. config.json contains valid configuration
  4. repositories reference existing directories with valid index.json
  5. all package manifests in all repositories are valid
  6. all installed packages reference valid repositories
  7. no dependency cycles in the installed state
  8. all installed dependencies are themselves installed

--fix applies conservative repairs: it creates the data directory, resets
a malformed config.json to {} and unregisters repositories whose
directory or index.json is missing or invalid. It never modifies
installed.json and never deletes any file outside the data directory.`,
		Args: noArgs,
		RunE: func(c *cobra.Command, args []string) error {
			// doctor diagnoses (and fixes) the config itself; do not
			// fail fast on a malformed config file here.
			e, err := envFromNoConfig(c)
			if err != nil {
				return err
			}
			fix, _ := c.Flags().GetBool("fix")
			if e.DryRun {
				e.verbosef("dry run: no repairs are applied")
			}
			rep, err := e.App.Doctor(fix && !e.DryRun)
			if err != nil {
				return err
			}
			if e.JSON {
				if err := e.emitJSON(map[string]any{
					"success": true,
					"healthy": rep.Healthy,
					"issues":  rep.Issues,
					"fixed":   rep.Fixed,
				}); err != nil {
					return err
				}
			} else {
				for _, line := range rep.Issues {
					e.printf("issue: %s\n", line)
				}
				for _, line := range rep.Fixed {
					e.printf("fixed: %s\n", line)
				}
				if rep.Healthy {
					if len(rep.Fixed) > 0 {
						e.printf("all detected problems were fixed\n")
					} else {
						e.printf("no problems detected\n")
					}
				}
			}
			if !rep.Healthy {
				// The report (text or JSON) is already complete; exit 20
				// without emitting a second message (SPEC Section 6.10).
				return exitcode.Silent(exitcode.OperationFailure)
			}
			return nil
		},
	}
	cmd.Flags().Bool("fix", false, "apply conservative repairs")
	return cmd
}
