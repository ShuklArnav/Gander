package cli

import (
	"github.com/spf13/cobra"
)

func newInstallCmd() *cobra.Command {
	cmd := &cobra.Command{
		Use:     "install <NAME>...",
		Aliases: []string{"add", "i"},
		Short:   "Install one or more packages",
		Long: `Install one or more packages.

The resolver greedily selects, for every package in the dependency
closure, the newest version satisfying all accumulated constraints (from
the request, --version, and every installed package), with no
backtracking. Already-installed packages at a satisfying version are kept.
Optional dependencies are reported but never installed automatically.`,
		Args: minimumNArgs(1),
		RunE: func(c *cobra.Command, args []string) error {
			e, err := envFrom(c)
			if err != nil {
				return err
			}
			ver, _ := c.Flags().GetString("version")
			scope, _ := c.Flags().GetStringSlice("repo")
			res, err := e.App.Install(args, ver, scope, e.DryRun)
			if err != nil {
				return err
			}
			if e.JSON {
				return e.emitJSON(map[string]any{
					"success":               true,
					"dry_run":               e.DryRun,
					"actions":               res.Actions,
					"optional_dependencies": res.Optional,
				})
			}
			changed := false
			for _, act := range res.Actions {
				e.verbosef("plan: %s %s %s (from %s)", act.Kind, act.Name, act.Version, act.Repo)
				switch act.Kind {
				case "keep":
					e.printf("%s %s is already installed\n", act.Name, act.Version)
				case "install":
					changed = true
					if e.DryRun {
						e.printf("Would install %s %s (from %s)\n", act.Name, act.Version, act.Repo)
					} else {
						e.printf("Installed %s %s (from %s)\n", act.Name, act.Version, act.Repo)
					}
				case "upgrade":
					changed = true
					if e.DryRun {
						e.printf("Would upgrade %s %s -> %s (from %s)\n", act.Name, act.From, act.Version, act.Repo)
					} else {
						e.printf("Upgraded %s %s -> %s (from %s)\n", act.Name, act.From, act.Version, act.Repo)
					}
				case "downgrade":
					changed = true
					if e.DryRun {
						e.printf("Would downgrade %s %s -> %s (from %s)\n", act.Name, act.From, act.Version, act.Repo)
					} else {
						e.printf("Downgraded %s %s -> %s (from %s)\n", act.Name, act.From, act.Version, act.Repo)
					}
				}
			}
			for _, od := range res.Optional {
				if !od.Satisfied {
					e.printf("optional dependency not installed: %s %s\n", od.Name, od.Constraint)
				}
			}
			if !changed {
				e.printf("nothing to do; all requested packages are installed\n")
			}
			if !e.DryRun && changed {
				e.verbosef("wrote installed.json")
			}
			return nil
		},
	}
	cmd.Flags().String("version", "", "pin to an exact version (single package only)")
	cmd.Flags().StringSlice("repo", nil, "restrict the resolution to this repository (repeatable)")
	return cmd
}
