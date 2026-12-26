package cli

import (
	"github.com/spf13/cobra"
)

func newRemoveCmd() *cobra.Command {
	cmd := &cobra.Command{
		Use:     "remove <NAME>...",
		Aliases: []string{"rm", "uninstall"},
		Short:   "Remove installed packages",
		Long: `Remove installed packages.

Without --cascade the removal fails when another installed package
depends on any target. With --cascade the depending packages are removed
as well, transitively. Setting the auto_cascade configuration key to
"true" behaves as if --cascade was always given.`,
		Args: minimumNArgs(1),
		RunE: func(c *cobra.Command, args []string) error {
			e, err := envFrom(c)
			if err != nil {
				return err
			}
			cascade, _ := c.Flags().GetBool("cascade")
			res, err := e.App.Remove(args, cascade, e.DryRun)
			if err != nil {
				return err
			}
			if e.JSON {
				return e.emitJSON(map[string]any{
					"success": true,
					"dry_run": e.DryRun,
					"cascade": res.Cascade,
					"removed": res.Removed,
				})
			}
			for _, p := range res.Removed {
				e.verbosef("plan: remove %s %s", p.Name, p.Version)
				if e.DryRun {
					e.printf("Would remove %s\n", p.Name)
				} else {
					e.printf("Removed %s\n", p.Name)
				}
			}
			if !e.DryRun && len(res.Removed) > 0 {
				e.verbosef("wrote installed.json")
			}
			return nil
		},
	}
	cmd.Flags().Bool("cascade", false, "also remove installed packages that depend on the targets")
	return cmd
}
