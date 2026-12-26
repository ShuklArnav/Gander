package cli

import (
	"github.com/spf13/cobra"
)

func newRepoCmd() *cobra.Command {
	cmd := &cobra.Command{
		Use:     "repo",
		Aliases: []string{"repositories"},
		Short:   "Manage local package repositories",
		Long: `Manage local package repositories.

A repository is a local directory containing an index.json file that lists
the packages it offers. Registering a repository never copies or modifies
it; pkg only remembers its absolute path.`,
		Args: unknownSubcommandArgs,
		// A runnable group command makes Cobra validate Args; bare 'pkg repo'
		// still shows help and exits 0.
		RunE: func(c *cobra.Command, args []string) error { return c.Help() },
	}
	cmd.AddCommand(newRepoAddCmd(), newRepoRemoveCmd(), newRepoListCmd())
	return cmd
}

func newRepoAddCmd() *cobra.Command {
	cmd := &cobra.Command{
		Use:   "add <PATH>... [--name NAME]",
		Short: "Register one or more repositories",
		Long: `Register one or more local directories as repositories.

Each directory must exist and contain a valid index.json. The repository
name defaults to the directory's basename; use --name to override it (only
with a single path). All repositories are validated before any are
registered.`,
		Args: minimumNArgs(1),
		RunE: func(c *cobra.Command, args []string) error {
			e, err := envFrom(c)
			if err != nil {
				return err
			}
			name, _ := c.Flags().GetString("name")
			infos, err := e.App.RepoAdd(args, name, e.DryRun)
			if err != nil {
				return err
			}
			for _, info := range infos {
				e.verbosef("repository '%s' -> '%s' (%d packages)", info.Name, info.Path, info.Packages)
			}
			if e.JSON {
				return e.emitJSON(map[string]any{
					"success":      true,
					"dry_run":      e.DryRun,
					"repositories": infos,
				})
			}
			for _, info := range infos {
				if e.DryRun {
					e.printf("Would add repository %s: %s\n", info.Name, info.Path)
				} else {
					e.printf("Added repository %s: %s\n", info.Name, info.Path)
				}
			}
			return nil
		},
	}
	cmd.Flags().String("name", "", "explicit repository name (single path only)")
	return cmd
}

func newRepoRemoveCmd() *cobra.Command {
	return &cobra.Command{
		Use:     "remove <NAME>...",
		Aliases: []string{"rm"},
		Short:   "Unregister repositories by name",
		Long: `Unregister repositories by name.

All names must be registered, or nothing is removed. The repository
directories are never touched, and installed packages from removed
repositories remain installed.`,
		Args: minimumNArgs(1),
		RunE: func(c *cobra.Command, args []string) error {
			e, err := envFrom(c)
			if err != nil {
				return err
			}
			removed, err := e.App.RepoRemove(args, e.DryRun)
			if err != nil {
				return err
			}
			if e.JSON {
				names := make([]string, 0, len(removed))
				for _, r := range removed {
					names = append(names, r.Name)
				}
				return e.emitJSON(map[string]any{
					"success": true,
					"dry_run": e.DryRun,
					"removed": names,
				})
			}
			for _, r := range removed {
				if e.DryRun {
					e.printf("Would remove repository %s\n", r.Name)
				} else {
					e.printf("Removed repository %s\n", r.Name)
				}
			}
			return nil
		},
	}
}

func newRepoListCmd() *cobra.Command {
	return &cobra.Command{
		Use:     "list",
		Aliases: []string{"ls"},
		Short:   "List registered repositories",
		Long: `List registered repositories.

Output is one line per repository, sorted by name: "<name>: <path>".`,
		Args: noArgs,
		RunE: func(c *cobra.Command, args []string) error {
			e, err := envFrom(c)
			if err != nil {
				return err
			}
			infos, err := e.App.RepoList()
			if err != nil {
				return err
			}
			e.verbosef("%d repository(ies) registered", len(infos))
			if e.JSON {
				return e.emitJSON(map[string]any{
					"success":      true,
					"repositories": infos,
				})
			}
			for _, info := range infos {
				e.printf("%s: %s\n", info.Name, info.Path)
			}
			return nil
		},
	}
}
