package cli

import (
	"strings"

	"github.com/spf13/cobra"
)

func newInfoCmd() *cobra.Command {
	return &cobra.Command{
		Use:     "info <NAME>",
		Aliases: []string{"show"},
		Short:   "Show metadata for a package",
		Long: `Show metadata for a package, installed or available.

If the package is installed, the installed version and its repository are
shown; otherwise the newest available version. A "latest available" line
appears when a newer version exists.`,
		Args: exactArgs(1),
		RunE: func(c *cobra.Command, args []string) error {
			e, err := envFrom(c)
			if err != nil {
				return err
			}
			res, err := e.App.Info(args[0])
			if err != nil {
				return err
			}
			if e.JSON {
				return e.emitJSON(map[string]any{
					"success": true,
					"package": res,
				})
			}
			e.printf("name: %s\n", res.Name)
			e.printf("version: %s\n", res.Version)
			e.printf("repo: %s\n", res.Repo)
			e.printf("description: %s\n", res.Description)
			if res.Installed {
				e.printf("installed: yes\n")
			} else {
				e.printf("installed: no\n")
			}
			if res.LatestAvailable != "" {
				e.printf("latest available: %s\n", res.LatestAvailable)
			}
			if len(res.Dependencies) == 0 {
				e.printf("dependencies: none\n")
			} else {
				e.printf("dependencies: %s\n", strings.Join(res.Dependencies, ", "))
			}
			if len(res.Optional) == 0 {
				e.printf("optional dependencies: none\n")
			} else {
				e.printf("optional dependencies: %s\n", strings.Join(res.Optional, ", "))
			}
			return nil
		},
	}
}
