"""pkg - a local package-manager simulator.

All data lives beneath a configurable data directory. The tool never
touches the network, never runs shell commands, and never writes
outside the data directory.
"""

__version__ = "0.1.0"


from pkg.cli import main  # noqa: F401