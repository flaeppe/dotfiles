"""Run `_review_pr_ref` from directories inside and outside the URL's repository."""

import os
import subprocess
import tempfile
import unittest
from pathlib import Path

FUNCTIONS = Path(__file__).resolve().parents[1] / "functions"
GIT_ENV = {
    "GIT_CONFIG_GLOBAL": os.devnull,
    "GIT_CONFIG_SYSTEM": os.devnull,
}
URL = "https://github.com/some-org/widgets/pull/42"


class ReviewPrRefTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.base = Path(temporary.name).resolve()
        self.clones = self.base / "clones"
        self.widgets = self.clones / "widgets"
        self.widgets.mkdir(parents=True)
        self.elsewhere = self.base / "elsewhere"
        self.elsewhere.mkdir()

    def make_repository(self, path):
        path.mkdir(parents=True, exist_ok=True)
        subprocess.run(
            ["git", "init", "-q", str(path)], env={**os.environ, **GIT_ENV}, check=True
        )

    def pr_ref(self, ref, cwd, clone_root=None):
        env = {**os.environ, **GIT_ENV}
        env.pop("REVIEW_CLONE_ROOT", None)
        if clone_root:
            env["REVIEW_CLONE_ROOT"] = str(clone_root)
        # The nix module wraps each file in a function; sourcing it is the same.
        script = f"source {FUNCTIONS}/_review_pr_ref.fish {ref}"
        return subprocess.run(
            ["fish", "--no-config", "-c", script],
            cwd=cwd,
            env=env,
            capture_output=True,
            text=True,
            check=False,
        )

    def test_returns_a_bare_number_unchanged(self):
        result = self.pr_ref("42", self.elsewhere)
        self.assertEqual(result.stdout, "42\n")

    def test_resolves_url_to_sibling_clone_of_current_repository(self):
        self.make_repository(self.clones / "gadgets")
        result = self.pr_ref(URL, self.clones / "gadgets")
        self.assertEqual(result.stdout, f"{self.widgets}\t42\n")

    def test_resolves_url_from_a_directory_outside_any_repository(self):
        result = self.pr_ref(URL, self.elsewhere, clone_root=self.clones)
        self.assertEqual(result.stdout, f"{self.widgets}\t42\n")

    def test_resolves_url_from_a_repository_with_no_sibling_of_that_name(self):
        self.make_repository(self.elsewhere / "notes")
        result = self.pr_ref(URL, self.elsewhere / "notes", clone_root=self.clones)
        self.assertEqual(result.stdout, f"{self.widgets}\t42\n")

    def test_rejects_url_outside_a_repository_without_a_clone_root(self):
        result = self.pr_ref(URL, self.elsewhere)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("REVIEW_CLONE_ROOT", result.stderr)

    def test_rejects_url_whose_clone_is_missing(self):
        result = self.pr_ref(
            "https://github.com/some-org/absent/pull/1",
            self.elsewhere,
            clone_root=self.clones,
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("no local clone of absent", result.stderr)


if __name__ == "__main__":
    unittest.main()
