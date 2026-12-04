"""Local shell-automation fixtures; never execute Flutter or real SDK."""
import importlib.util
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

MODULE = Path(__file__).resolve().parents[1] / "verify.py"
spec = importlib.util.spec_from_file_location("verify_gate", MODULE)
gate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gate)


class VerifyFixtures(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="fms fixture ")
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name).resolve()
        root_patch = patch.object(gate, "ROOT", self.root)
        root_patch.start()
        self.addCleanup(root_patch.stop)
        (self.root / "lib").mkdir()
        (self.root / "lib/main.dart").write_text("void main() {}\n")
        (self.root / "coverage").mkdir()
        self.lcov = self.root / "coverage/lcov.info"

    def test_seed_validation(self):
        self.assertEqual(gate.parse_args(["--randomize-seed", "20261130"]).randomize_seed, 20261130)
        for args in [["--randomize-seed", "0"], ["--randomize-seed", "-1"],
                     ["--randomize-seed", "random"], ["--unknown"], ["--randomize", "1"]]:
            with self.assertRaises(SystemExit):
                gate.parse_args(args)

    def test_coverage_counts_not_frequency(self):
        self.lcov.write_text("SF:lib/main.dart\nDA:1,500\nDA:2,0\nLF:2\nLH:1\nend_of_record\n")
        self.assertEqual(gate.lcov_summary(self.lcov), {"main.dart": (1, 2)})

    def test_invalid_lcov(self):
        valid = "SF:lib/main.dart\nDA:1,1\nLF:1\nLH:1\nend_of_record\n"
        for content in ["", valid + valid, valid.replace("LH:1", "LH:0"),
                        valid.replace("DA:1,1", "DA:1,1\nDA:1,2"),
                        valid.replace("lib/main.dart", "/outside.dart"),
                        valid.replace("end_of_record\n", ""),
                        "SF:lib/main.dart\nLF:0\nLH:0\nend_of_record\n"]:
            self.lcov.write_text(content)
            with self.subTest(content=content), self.assertRaises(gate.GateError):
                gate.lcov_summary(self.lcov)

    def test_coverage_backup_and_recovery(self):
        self.lcov.write_text("previous")
        run = gate.CoverageRun()
        run.prepare()
        self.assertFalse(self.lcov.exists())
        self.lcov.write_text("failed")
        run.recover()
        self.assertEqual(self.lcov.read_text(), "previous")
        self.assertEqual((run.backup / "failed-current.info").read_text(), "failed")

    def test_backup_move_failure_does_not_move_prior_artifact_during_recovery(self):
        self.lcov.write_text("previous")
        run = gate.CoverageRun()
        with patch.object(Path, "rename", side_effect=OSError("synthetic failure")):
            with self.assertRaises(OSError):
                run.prepare()
        run.recover()
        self.assertEqual(self.lcov.read_text(), "previous")

    def test_no_prior_coverage(self):
        run = gate.CoverageRun()
        run.prepare()
        self.lcov.write_text("bad")
        run.recover()
        self.assertFalse(self.lcov.exists())
        self.assertEqual((run.backup / "failed-current.info").read_text(), "bad")

    def test_protected_snapshot_detects_ignored_new_output(self):
        path = self.root / "lib/l10n/generated"
        path.mkdir(parents=True)
        (path / "app_localizations.dart").write_text("first")
        old = gate.snapshot()
        (path / "unexpected.dart").write_text("second")
        with self.assertRaises(gate.GateError):
            gate.check_protected(old)

    def test_protected_snapshot_detects_modified_output(self):
        path = self.root / "pubspec.lock"
        path.write_text("original")
        old = gate.snapshot()
        path.write_text("different")
        with self.assertRaises(gate.GateError):
            gate.check_protected(old)

    def test_symlink_coverage_rejected(self):
        target = self.root / "target"
        target.write_text("unchanged")
        self.lcov.symlink_to(target)
        with self.assertRaises(gate.GateError):
            gate.CoverageRun().prepare()
        self.assertEqual(target.read_text(), "unchanged")


if __name__ == "__main__":
    unittest.main()
