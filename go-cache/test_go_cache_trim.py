import os
import shutil
import subprocess
import tempfile
import time
import unittest

SCRIPT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "go-cache-trim.sh")
SKIPPED_LINE = "go-cache-trim: skipped, a go command is running"
MEGABYTE = 1024 * 1024
# A name no real command has, so a go command running on the machine running
# the tests cannot change the outcome.
GO_PROCESS_NAME = "go-cache-trim-test-go"
LAUNCHD_PATH = "/usr/bin:/bin"


def is_go_running():
    return (
        subprocess.run(["pgrep", "-x", GO_PROCESS_NAME], capture_output=True).returncode
        == 0
    )


class TrimTestCase(unittest.TestCase):
    def setUp(self):
        self.root = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.root)
        self.cache_dir = os.path.join(self.root, "go-build")
        os.mkdir(self.cache_dir)

    def fill_cache(self, megabytes):
        """Writes one 1 MB file per megabyte, file 0 the oldest; returns the paths."""
        now = time.time()
        paths = []
        for index in range(megabytes):
            path = os.path.join(self.cache_dir, f"entry-{index}")
            with open(path, "wb") as entry:
                entry.write(b"x" * MEGABYTE)
            os.utime(path, (now - 600 + index, now - 600 + index))
            paths.append(path)
        return paths

    def run_trim(self, max_size_mb):
        env = {
            "PATH": LAUNCHD_PATH,
            "GO_CACHE_DIR": self.cache_dir,
            "GO_CACHE_MAX_SIZE_MB": str(max_size_mb),
            "GO_CACHE_GO_PROCESS": GO_PROCESS_NAME,
        }
        return subprocess.run(
            ["/bin/sh", SCRIPT], env=env, capture_output=True, text=True
        )

    def start_go_command(self):
        """Starts a process named GO_PROCESS_NAME, as a running go command is."""
        fake_go = os.path.join(self.root, GO_PROCESS_NAME)
        os.symlink("/bin/sleep", fake_go)
        process = subprocess.Popen([fake_go, "60"])
        self.addCleanup(process.wait)
        self.addCleanup(process.kill)
        deadline = time.time() + 5
        while not is_go_running():
            self.assertLess(time.time(), deadline, "fake go process never appeared")
            time.sleep(0.05)


class TestGoCommandRunning(TrimTestCase):
    def test_busy_cache_under_twice_the_cap_is_left_alone(self):
        paths = self.fill_cache(3)
        self.start_go_command()

        result = self.run_trim(max_size_mb=2)

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), SKIPPED_LINE)
        self.assertTrue(all(os.path.exists(path) for path in paths))

    def test_busy_cache_over_twice_the_cap_is_trimmed(self):
        paths = self.fill_cache(3)
        self.start_go_command()

        result = self.run_trim(max_size_mb=1)

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn("skipped", result.stdout)
        self.assertFalse(os.path.exists(paths[0]))
        self.assertTrue(os.path.exists(paths[-1]))


class TestNoGoCommandRunning(TrimTestCase):
    def test_idle_cache_over_the_cap_is_trimmed(self):
        paths = self.fill_cache(3)

        result = self.run_trim(max_size_mb=2)

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn("skipped", result.stdout)
        self.assertFalse(os.path.exists(paths[0]))
        self.assertTrue(os.path.exists(paths[-1]))


if __name__ == "__main__":
    unittest.main()
