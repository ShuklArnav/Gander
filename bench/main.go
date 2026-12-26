// Command pkg is a local package-manager simulator.
//
// It manages simulated repositories, package metadata, installed-package
// state and configuration entirely inside a local data directory. It never
// performs network requests, runs shell commands or modifies anything
// outside its data directory.
package main

import (
	"os"

	"example.com/pkg/internal/cli"
)

func main() {
	os.Exit(cli.Execute(os.Args[1:], os.Stdout, os.Stderr))
}
