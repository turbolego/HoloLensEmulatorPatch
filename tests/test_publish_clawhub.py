import importlib.util
import io
import sys
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest.mock import patch


MODULE_PATH = Path(__file__).resolve().parents[1] / "scripts" / "publish-clawhub.py"
SPEC = importlib.util.spec_from_file_location("publish_clawhub", MODULE_PATH)
publisher = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(publisher)


class PublishClawHubTests(unittest.TestCase):
    def test_version_comes_from_skill_frontmatter(self):
        self.assertEqual(publisher.read_version(), "1.0.0")

    def test_bundle_contains_only_skill_files_at_bundle_root(self):
        files = publisher.skill_files()
        paths = [path for path, _ in files]
        self.assertEqual(paths, ["SKILL.md"])
        payload = publisher.build_payload("1.0.0", files)
        self.assertEqual([item["path"] for item in payload["files"]], ["SKILL.md"])
        self.assertEqual(payload["slug"], "hololens-1-emulator")

    @patch.object(publisher, "remote_versions", return_value=[])
    @patch.object(publisher, "publication", return_value={})
    def test_first_release_uses_declared_version(self, _publication, _versions):
        self.assertEqual(publisher.next_version(), "1.0.0")

    @patch.object(publisher, "remote_versions", return_value=["1.0.0", "2.4.9"])
    @patch.object(publisher, "publication", return_value={})
    def test_bump_moves_past_highest_registry_version(self, _publication, _versions):
        self.assertEqual(publisher.next_version(), "2.4.10")

    @patch.object(publisher, "remote_versions", return_value=[])
    @patch.object(
        publisher,
        "publication",
        return_value={"publication": {"version": "1.0.0", "stage": "published"}},
    )
    def test_published_declared_version_is_never_reused(self, _publication, _versions):
        self.assertEqual(publisher.next_version(), "1.0.1")

    @patch.object(
        publisher,
        "publication",
        return_value={"publication": {"version": "1.0.0", "stage": "pending_checks"}},
    )
    def test_pending_release_must_be_retried_before_bumping(self, _publication):
        with self.assertRaisesRegex(SystemExit, "retry that version"):
            publisher.next_version()

    def test_dry_run_can_preview_a_resolved_future_version(self):
        output = io.StringIO()
        with patch.object(sys, "argv", [
            "publish-clawhub.py", "publish", "--version", "1.0.1", "--dry-run"
        ]), redirect_stdout(output):
            publisher.main()
        self.assertIn('"version": "1.0.1"', output.getvalue())


if __name__ == "__main__":
    unittest.main()
