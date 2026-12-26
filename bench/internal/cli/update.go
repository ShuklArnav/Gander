package cli

import (
	"github.com/spf13/cobra"
)

func newUpdateCmd() *cobra.Command {
	cmd := &cobra.Command{
		Use:     "update [<NAME>...]",
		Aliases: []string{"up"},
		Short:   "Update installed packages",
		Long: `Update installed packages.

Each target is upgraded to the newest version that satisfies the
constraints of every installed package that depends on it; updates never
downgrade and never break installed dependents. Without arguments every
installed package is considered.`,
		Args: arbitraryArgs,
		RunE: func(c *cobra.Command, args []string) error {
			e, err := envFrom(c)
			if err != nil {
				return err
			}
			scope, _ := c.Flags().GetStringSlice("repo")
			res, err := e.App.Update(args, scope, e.DryRun)
			if err != nil {
				return err
			}
			if e.JSON {
				return e.emitJSON(map[string]any{
					"success":    true,
					"dry_run":    e.DryRun,
					"updated":    res.Updated,
					"up_to_date": res.UpToDate,
				})
			}
			updates := 0
			for _, u := range res.Updated {
				updates++
				e.verbosef("plan: update %s %s -> %s (from %s)", u.Name, u.From, u.To, u.Repo)
				if u.From == "" {
					if e.DryRun {
						e.printf("Would install %s %s (from %s)\n", u.Name, u.To, u.Repo)
					} else {
						e.printf("Installed %s %s (from %s)\n", u.Name, u.To, u.Repo)
					}
					continue
				}
				if e.DryRun {
					e.printf("Would update %s %s -> %s\n", u.Name, u.From, u.To)
				} else {
					e.printf("Updated %s %s -> %s\n", u.Name, u.From, u.To)
				}
			}
			for _, n := range res.UpToDate {
				e.printf("%s is up to date\n", n)
			}
			if updates == 0 && len(res.UpToDate) == 0 {
				e.printf("nothing to update\n")
			}
			if !e.DryRun && updates > 0 {
				e.verbosef("wrote installed.json")
			}
			return nil
		},
	}
	cmd.Flags().StringSlice("repo", nil, "restrict the update to this repository (repeatable)")
	return cmd
}
