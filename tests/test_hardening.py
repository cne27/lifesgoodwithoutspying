"""Root file handling and parsing that a local, non-root process could otherwise steer."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


LIB = Path(__file__).resolve().parents[1] / "app/init/nospy-lib.sh"
SHELL = os.environ.get("TEST_SHELL", "sh")


def sh(script, **env):
    return subprocess.run(
        [SHELL, "-c", '. "$LIB"\n' + script], capture_output=True, text=True,
        env=dict(os.environ, LIB=str(LIB), **env),
    )


class ProcExeTableTest(unittest.TestCase):
    def table(self, listing):
        fake_ls = "ls() { printf '%s\\n' \"$LISTING\"; }\nproc_exe_table\n"
        return sh(fake_ls, LISTING=listing).stdout.splitlines()

    def test_a_plain_entry(self):
        line = "lrwxrwxrwx 1 root root 0 Nov 28 18:29 /proc/42/exe -> /usr/sbin/admanager"
        self.assertEqual(self.table(line), ["42 /usr/sbin/admanager"])

    def test_an_arrow_in_the_target_cannot_name_another_pid(self):
        line = ("lrwxrwxrwx 1 app app 0 Nov 28 18:29 /proc/42/exe -> "
                "/tmp/x/a -> /usr/sbin/admanager /proc/1/exe")
        rows = self.table(line)
        self.assertEqual(len(rows), 1)
        self.assertTrue(rows[0].startswith("42 "), rows)
        self.assertNotIn("1 /usr/sbin/admanager", rows)

    def test_a_deleted_binary_still_matches_its_path(self):
        line = "lrwxrwxrwx 1 root root 0 Nov 28 18:29 /proc/7/exe -> /usr/sbin/admanager (deleted)"
        self.assertEqual(self.table(line), ["7 /usr/sbin/admanager"])


class ShellQuoteTest(unittest.TestCase):
    def test_round_trip_through_a_shell(self):
        value = "{\"a\":\"it's $(touch /nope) `x` ; done\"}"
        out = sh('eval "printf %s $(shell_quote "$V")"', V=value)
        self.assertEqual(out.returncode, 0, out.stderr)
        self.assertEqual(out.stdout, value)


class PrivateDirTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.dir = self.root / "run"

    def make(self):
        return sh('private_dir "$D"', D=str(self.dir)).returncode

    def test_creates_a_700_directory(self):
        self.assertEqual(self.make(), 0)
        self.assertEqual(self.dir.stat().st_mode & 0o777, 0o700)

    def test_reuses_its_own_directory(self):
        self.make()
        (self.dir / "keep").touch()
        self.assertEqual(self.make(), 0)
        self.assertTrue((self.dir / "keep").exists())

    def test_a_squatting_symlink_is_moved_aside_not_followed(self):
        target = self.root / "elsewhere"
        target.mkdir()
        self.dir.symlink_to(target)
        self.assertEqual(self.make(), 0)
        self.assertFalse(self.dir.is_symlink())
        self.assertTrue(target.is_dir())
        self.assertEqual(list(target.iterdir()), [])

    def test_a_loose_directory_is_replaced(self):
        self.dir.mkdir(mode=0o777)
        os.chmod(self.dir, 0o777)
        self.assertEqual(self.make(), 0)
        self.assertEqual(self.dir.stat().st_mode & 0o777, 0o700)


class AtomicWriteTest(unittest.TestCase):
    def test_a_planted_symlink_is_replaced_not_written_through(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            victim = root / "victim"
            victim.write_text("keep\n", encoding="utf-8")
            dest = root / "pidfile"
            dest.symlink_to(victim)
            out = sh('printf "123\\n" | atomic_write "$P"', P=str(dest))
            self.assertEqual(out.returncode, 0, out.stderr)
            self.assertEqual(victim.read_text(encoding="utf-8"), "keep\n")
            self.assertFalse(dest.is_symlink())
            self.assertEqual(dest.read_text(encoding="utf-8"), "123\n")


class JailStagingTest(unittest.TestCase):
    def test_the_copy_is_staged_outside_the_apps_etc(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            etc = root / "jail" / "app" / "etc"
            etc.mkdir(parents=True)
            (etc / "hosts").write_text("old\n", encoding="utf-8")
            live = root / "hosts"
            live.write_text("new\n", encoding="utf-8")
            trace = 'mktemp() { echo "$*" >> "$TRACE"; command mktemp "$@"; }\n'
            out = sh(trace + 'JAIL_ROOT="$J"\nJAIL_HOSTS_SRC="$S"\njail_hosts_sync\n',
                     J=str(root / "jail"), S=str(live), TRACE=str(root / "trace"))
            self.assertEqual(out.stdout.strip(), "1", out.stderr)
            self.assertEqual((etc / "hosts").read_text(encoding="utf-8"), "new\n")
            made = (root / "trace").read_text(encoding="utf-8")
            self.assertIn(".lifesgoodwithoutspying-stage/", made)
            self.assertNotIn(str(etc), made)
            self.assertEqual(sorted(p.name for p in etc.iterdir()), ["hosts"])


if __name__ == "__main__":
    unittest.main()
