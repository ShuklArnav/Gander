package cli

import (
	"github.com/spf13/cobra"
)

func newConfigCmd() *cobra.Command {
	cmd := &cobra.Command{
		Use:   "config",
		Short: "Read and write pkg configuration",
		Long: `Read and write pkg configuration.

Configuration is stored in config.json inside the data directory as string
values. Defined keys:

  auto_cascade   "true"/"false": make remove behave as if --cascade was given
  default_repo   restrict search/install/update to this repository when
                 --repo is not given

Keys must match ^[a-z][a-z0-9_-]*$; unknown keys are preserved.`,
		Args: unknownSubcommandArgs,
		// A runnable group command makes Cobra validate Args; bare 'pkg
		// config' still shows help and exits 0.
		RunE: func(c *cobra.Command, args []string) error { return c.Help() },
	}
	cmd.AddCommand(newConfigGetCmd(), newConfigSetCmd(), newConfigUnsetCmd())
	return cmd
}

func newConfigGetCmd() *cobra.Command {
	return &cobra.Command{
		Use:   "get <KEY>",
		Short: "Print the value of a configuration key",
		Long: `Print the value of a configuration key.

Prints "<key> = <value>", or "<key> = not set" when the key is unset.`,
		Args: exactArgs(1),
		RunE: func(c *cobra.Command, args []string) error {
			e, err := envFrom(c)
			if err != nil {
				return err
			}
			res, err := e.App.ConfigGet(args[0])
			if err != nil {
				return err
			}
			if e.JSON {
				return e.emitJSON(map[string]any{
					"success": true,
					"key":     res.Key,
					"value":   res.Value,
					"set":     res.Set,
				})
			}
			e.printf("%s = %s\n", res.Key, res.Value)
			return nil
		},
	}
}

func newConfigSetCmd() *cobra.Command {
	return &cobra.Command{
		Use:   "set <KEY> <VALUE>",
		Short: "Set a configuration key",
		Long: `Set a configuration key.

The key must match ^[a-z][a-z0-9_-]*$; values of the defined keys are
validated (auto_cascade: "true"/"false", default_repo: a repository
name). With --dry-run the value is checked and reported but not written.`,
		Args: exactArgs(2),
		RunE: func(c *cobra.Command, args []string) error {
			e, err := envFrom(c)
			if err != nil {
				return err
			}
			res, err := e.App.ConfigSet(args[0], args[1], e.DryRun)
			if err != nil {
				return err
			}
			if e.JSON {
				return e.emitJSON(map[string]any{
					"success": true,
					"key":     res.Key,
					"value":   res.Value,
					"dry_run": res.DryRun,
				})
			}
			if e.DryRun {
				e.printf("Would set %s = %s\n", res.Key, res.Value)
			} else {
				e.printf("Set %s = %s\n", res.Key, res.Value)
			}
			return nil
		},
	}
}

func newConfigUnsetCmd() *cobra.Command {
	return &cobra.Command{
		Use:   "unset <KEY>",
		Short: "Remove a configuration key",
		Long: `Remove a configuration key.

Prints "Unset <key>" if the key existed, or "<key> was already unset"
otherwise.`,
		Args: exactArgs(1),
		RunE: func(c *cobra.Command, args []string) error {
			e, err := envFrom(c)
			if err != nil {
				return err
			}
			res, err := e.App.ConfigUnset(args[0], e.DryRun)
			if err != nil {
				return err
			}
			if e.JSON {
				return e.emitJSON(map[string]any{
					"success": true,
					"key":     res.Key,
					"removed": res.Removed,
					"dry_run": res.DryRun,
				})
			}
			if e.DryRun && res.Removed {
				e.printf("Would unset %s\n", res.Key)
			} else if res.Removed {
				e.printf("Unset %s\n", res.Key)
			} else {
				e.printf("%s was already unset\n", res.Key)
			}
			return nil
		},
	}
}
