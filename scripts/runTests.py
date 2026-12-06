###########
# Imports #
###########

import shutil
import sys
from pathlib import Path
from subprocess import DEVNULL, run

###########
# GLOBALS #
###########

ROOT = Path(__file__).resolve().parent.parent.absolute()
TESTS = sorted(FILE for FILE in (ROOT / "test").rglob("*.goose"))
SAMPLE = ROOT / "sample" / "main.goose"
BUILD = ROOT / "build"

(BUILD / "sample").mkdir(parents=True, exist_ok=True)
(BUILD / "test").mkdir(parents=True, exist_ok=True)


goose = shutil.which("goose")
if goose is None:
    print("\033[31m", "Cannot find `goose` on path", "\033[0m")
    sys.exit(1)
GOOSE = Path(goose)


def main() -> None:

    ##############
    # Formatting #
    ##############

    run([
        GOOSE, "format",
			ROOT / "bench",
			ROOT / "sample",
			ROOT / "src",
			ROOT / "test",
    ], cwd=ROOT, check=True)
    print("Formatted.")

    ################
    # Typechecking #
    ################

	# Typecheck tests
    for FILE in TESTS:
        run([GOOSE, "check", FILE], cwd=ROOT, check=True)
    print("Typechecked tests", end="\r")

	# Typecheck sample
    run([GOOSE, "check", SAMPLE], cwd=ROOT, check=True)
    print("Typechecked sample", end="\r")

    print("Typechecked.      ")

    ############
    # Building #
    ############

	# Build tests
    for FILE in TESTS:
        run([
			GOOSE, "build", FILE,
				"-o", str(BUILD / "test") + "/",
				"--debug",
		], cwd=ROOT, check=True)
    print("Built tests", end="\r")

    # Build sample
    run([
		GOOSE, "build", SAMPLE,
			"-o", str(BUILD / "sample") + "/",
			"--debug",
	], cwd=ROOT, check=True)
    print("Built sample", end="\r")

    print("Built.      ")

    ###########
    # Running #
    ###########

	# Run tests
    for FILE in TESTS:
        run([BUILD / "test" / FILE.stem], cwd=ROOT, check=True, stdout=DEVNULL)
    print("Ran tests", end="\r")

    # Run sample
    run([BUILD / "sample" / "main"], cwd=ROOT, check=True, stdout=DEVNULL)
    print("Ran sample", end="\r")

    print("All tests passed.")


if __name__ == "__main__":
    main()