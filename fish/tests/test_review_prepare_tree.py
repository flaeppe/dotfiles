"""Run `_review_prepare_tree` against a throwaway repo with a linked node_modules."""

import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

FUNCTIONS = Path(__file__).resolve().parents[1] / "functions"
GIT_ENV = {
    "GIT_AUTHOR_NAME": "t",
    "GIT_AUTHOR_EMAIL": "t@example.invalid",
    "GIT_COMMITTER_NAME": "t",
    "GIT_COMMITTER_EMAIL": "t@example.invalid",
    "GIT_CONFIG_GLOBAL": os.devnull,
    "GIT_CONFIG_SYSTEM": os.devnull,
}

# The nix module wraps each file in `function <name> ... end`; sourcing a file with its
# arguments is the same thing without nix.
PRELUDE = f"""
for file in {FUNCTIONS}/_*.fish
    set -l name (basename $file .fish)
    eval "function $name; source $file \\$argv; end"
end
"""


def git(cwd, *args):
    return subprocess.run(
        ["git", *args],
        cwd=cwd,
        env={**os.environ, **GIT_ENV},
        capture_output=True,
        text=True,
        check=True,
    ).stdout.strip()


def write_package(directory, name):
    directory.mkdir(parents=True, exist_ok=True)
    (directory / "package.json").write_text(json.dumps({"name": name}))


class WorkspaceLinkWarningTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve() / "repo"
        self.root.mkdir()
        git(self.root, "init", "-q", "-b", "master")
        write_package(self.root, "monorepo")
        for package in ("acl", "subledger"):
            write_package(self.root / "packages" / package, f"@scope/{package}")
        git(self.root, "add", "-A")
        git(self.root, "commit", "-q", "-m", "base")
        git(self.root, "worktree", "add", "-q", str(self.root / ".worktrees" / "t"))
        self.tree = self.root / ".worktrees" / "t"

    def install(self, *hoisted):
        for name in hoisted:
            write_package(
                self.root / "node_modules" / "@scope" / name, f"@scope/{name}"
            )

    def prepare(self):
        result = subprocess.run(
            [
                "fish",
                "--no-config",
                "-c",
                f"{PRELUDE}\n_review_prepare_tree {self.root} {self.tree} head 7 2>&1",
            ],
            cwd=self.root,
            env={**os.environ, **GIT_ENV},
            capture_output=True,
            text=True,
            check=False,
        )
        return result.stdout

    def test_package_missing_from_the_linked_install_is_named(self):
        self.install("acl")
        output = self.prepare()
        self.assertIn(
            "WARNING: workspace package @scope/subledger is not in the linked",
            output,
        )
        self.assertNotIn("@scope/acl is not in", output)

    def test_complete_install_warns_of_nothing(self):
        self.install("acl", "subledger")
        self.assertNotIn("workspace package", self.prepare())

    def test_install_hoisting_no_workspace_package_is_not_judged(self):
        self.install()
        (self.root / "node_modules").mkdir(exist_ok=True)
        self.assertNotIn("workspace package", self.prepare())


if __name__ == "__main__":
    unittest.main()
