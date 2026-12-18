"""Run the package suite with an offline library upgrade from an earlier Git revision."""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile

os.chdir(Path(__file__).resolve().parents[1])
os.environ.setdefault("NotificationTimeoutSeconds", "600")


def git(*args):
    return subprocess.run(["git", *args], check=True, timeout=30, stdout=subprocess.PIPE).stdout


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("revision", help="Git revision containing the previous edition, e.g. origin/main")
    revision = parser.parse_args().revision
    commit = git("rev-parse", "--verify", "--end-of-options", revision + "^{commit}").decode().strip()
    with tempfile.TemporaryDirectory(prefix="hanzi-edition-") as old:
        for resource in ("current", "reader", "ink", "dictionary", "atlas"):
            name = resource + ".json"
            (Path(old) / name).write_bytes(git("show", commit + ":Library/" + name))
        print("Checking update from", commit, flush=True)
        result = subprocess.run(["swift", "test", "--disable-automatic-resolution", "-j", "4"],
                                env={**os.environ, "HANZI_PREVIOUS_LIBRARY": old}, timeout=570)
        return result.returncode


if __name__ == "__main__":
    raise SystemExit(main())
