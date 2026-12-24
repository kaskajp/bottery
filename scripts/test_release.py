import os
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import release


def feed(version, build):
    item = release.Release(version, build)
    return f"""<rss xmlns:s="{release.NS['s']}"><channel><item>
      <s:version>{build}</s:version>
      <enclosure url="{item.prefix}{item.filename}"/>
    </item></channel></rss>"""


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.addCleanup(os.chdir, Path.cwd())
        os.chdir(temp.name)

    def test_build_numbers_increase_across_beta_and_stable_versions(self):
        beta = release.next_release("1.0.0-beta.10", feed("1.0.0-beta.9", 54))
        self.assertEqual(beta.build, 55)
        stable = release.next_release("1.0.0", feed(beta.version, beta.build))
        self.assertEqual(stable.build, 56)
        self.assertEqual(release.next_release("1.0.1", feed("1.0.0", 56)).build, 57)
        for invalid in ("1.0.0-beta.10", "1.0.0", "0.9.9", "../1.0.1"):
            with self.subTest(version=invalid), self.assertRaises(ValueError):
                release.next_release(invalid, feed("1.0.0", 56))

    def test_notes_are_rendered_from_the_release_markdown(self):
        item = release.Release("1.0.1", 7)
        item.notes.parent.mkdir()
        item.notes.write_text("**Faster** updates.\n\n- One click\n- Two accounts")
        html = release.render_notes(item)
        self.assertIn("<strong>Faster</strong>", html)
        self.assertIn("<li>Two accounts</li>", html)
        for unsafe in ("[local](file:///private)", "![tracker](https://example.org/a)", "api_key = sample"):
            item.notes.write_text(unsafe)
            with self.assertRaises(ValueError):
                release.render_notes(item)

    def test_feed_commit_excludes_the_working_tree_and_staging_area(self):
        release.git("init", "--quiet")
        release.git("config", "user.name", "Test")
        release.git("config", "user.email", "test@example.invalid")
        Path("appcast.xml").write_text("before")
        release.git("add", "appcast.xml")
        release.git("commit", "-qm", "Initial feed")
        Path("unrelated").write_text("local")
        release.git("add", "unrelated")
        parent = release.git("rev-parse", "HEAD")
        new = release.feed_commit(parent, b"after", "1.2.3")
        self.assertEqual(release.git("ls-tree", "--name-only", new), "appcast.xml")
        self.assertEqual(release.git("show", new + ":appcast.xml"), "after")
        self.assertEqual(release.git("diff", "--cached", "--name-only"), "unrelated")
        self.assertEqual(release.git("rev-parse", "HEAD"), parent)

    def test_a_replaced_download_blocks_promotion(self):
        item = release.Release("1.0.1", 7)
        Path(item.filename).write_bytes(b"local")
        with patch.object(release, "download", return_value=b"changed"):
            with self.assertRaisesRegex(ValueError, "differs"):
                release.verify_download(item, Path("."))

    def test_signing_failure_does_not_log_private_output(self):
        result = subprocess.CompletedProcess([], 1, b"account details", b"private diagnostic")
        with patch.object(subprocess, "run", return_value=result), patch("sys.stderr") as stderr:
            with self.assertRaises(ValueError) as error:
                release.run("xcrun", "notarytool", "submit", "private argument", private=True)
            self.assertNotIn("private", str(error.exception))
            stderr.buffer.write.assert_not_called()
