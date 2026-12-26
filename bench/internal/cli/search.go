package cli

import (
	"github.com/spf13/cobra"
)

func newSearchCmd() *cobra.Command {
	cmd := &cobra.Command{
		Use:     "search <QUERY>",
		Aliases: []string{"find"},
		Short:   "Search packages by name or description",
		Long: `Search packages by name or description.

The query is matched as a case-insensitive substring against both package
names and descriptions. Results are sorted by package name, then by
version newest first. If no packages match, a "no packages match" line is
printed.`,
		Args: exactArgs(1),
		RunE: func(c *cobra.Command, args []string) error {
			e, err := envFrom(c)
			if err != nil {
				return err
			}
			scope, _ := c.Flags().GetStringSlice("repo")
			entries, err := e.App.Search(args[0], scope)
			if err != nil {
				return err
			}
			e.verbosef("%d result(s)", len(entries))
			if e.JSON {
				return e.emitJSON(map[string]any{
					"success":  true,
					"query":    args[0],
					"packages": entries,
				})
			}
			if len(entries) == 0 {
				e.printf("no packages match '%s'\n", args[0])
				return nil
			}
			for _, en := range entries {
				e.printf("%s %s - %s (%s)\n", en.Name, en.Version, en.Description, en.Repo)
			}
			return nil
		},
	}
	cmd.Flags().StringSlice("repo", nil, "restrict the search to this repository (repeatable)")
	return cmd
}
