"""End-to-end command-log fixtures for the real Bash entrypoint in a temp Git repo."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


SCRIPTS = Path(__file__).resolve().parents[1]
FAKE_FVM = """#!/usr/bin/env python3
import json, os, sys
from pathlib import Path
args = sys.argv[1:]
with open(os.environ['FMS_FIXTURE_LOG'], 'a') as log:
    log.write(json.dumps({'cwd': os.getcwd(), 'args': args}) + '\\n')
if args == ['flutter','--version','--machine']:
    print(json.dumps({'frameworkVersion':'3.44.8','dartSdkVersion':'3.12.2'}))
if args[:2] == ['flutter','analyze'] and os.environ.get('FMS_FIXTURE_FAIL'):
    sys.exit(23)
if args == ['flutter','gen-l10n'] and os.environ.get('FMS_FIXTURE_DRIFT'):
    Path('lib/l10n/generated/unexpected.dart').write_text('synthetic drift')
if args == ['dart','run','build_runner','build'] and os.environ.get('FMS_FIXTURE_DRIFT_SCHEMA'):
    Path('lib/core/storage/data/candidate_schema_database.g.dart').write_text('changed synthetic generated drift')
if args == ['dart','run','build_runner','build'] and os.environ.get('FMS_FIXTURE_DRIFT_MASTER'):
    Path('lib/features/master_data/data/master_bundle_database.g.dart').write_text('changed synthetic master drift')
if args == ['dart','run','build_runner','build'] and os.environ.get('FMS_FIXTURE_DRIFT_INVENTORY'):
    Path('lib/features/inventory/data/inventory_candidate_database.g.dart').write_text('changed synthetic inventory drift')
if args == ['dart','run','build_runner','build'] and os.environ.get('FMS_FIXTURE_DRIFT_FUEL'):
    Path('lib/features/fuel_calibration/data/fuel_candidate_database.g.dart').write_text('changed synthetic fuel drift')
if args == ['dart','run','build_runner','build'] and os.environ.get('FMS_FIXTURE_DRIFT_WORK'):
    Path('lib/features/work_sessions/data/work_candidate_database.g.dart').write_text('changed synthetic work drift')
if args == ['flutter','test','--coverage']:
    Path('coverage/lcov.info').write_text('SF:lib/main.dart\\nDA:1,1\\nLF:1\\nLH:1\\nend_of_record\\n')
"""


class CliFixtures(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="fms external ")
        self.addCleanup(tmp.cleanup)
        self.outer = Path(tmp.name).resolve()
        self.root = self.outer / "checkout with spaces"
        self.root.mkdir()
        scripts = self.root / "scripts"
        scripts.mkdir()
        for file in ("verify.sh", "verify.py"):
            shutil.copy2(SCRIPTS / file, scripts / file)
        files = {
            ".fvmrc": '{"flutter":"3.44.8"}',
            "pubspec.yaml": "synthetic",
            "pubspec.lock": "synthetic",
            "analysis_options.yaml": "synthetic",
            "l10n.yaml": "synthetic",
            "lib/l10n/app_id.arb": "{}",
            "lib/l10n/app_en.arb": "{}",
            "lib/l10n/generated/app_localizations.dart": "synthetic",
            "lib/l10n/generated/app_localizations_id.dart": "synthetic",
            "lib/l10n/generated/app_localizations_en.dart": "synthetic",
            "lib/app/di/injection.config.dart": "synthetic",
            "lib/core/storage/data/candidate_schema.drift": "synthetic schema",
            "lib/core/storage/data/candidate_schema_database.g.dart": "synthetic generated drift",
            "lib/features/master_data/data/master_bundle_schema.drift": "synthetic master schema",
            "lib/features/master_data/data/master_bundle_database.g.dart": "synthetic generated master drift",
            "lib/features/inventory/data/inventory_candidate_schema.drift": "synthetic inventory schema",
            "lib/features/inventory/data/inventory_candidate_database.g.dart": "synthetic generated inventory drift",
            "lib/features/fuel_calibration/data/fuel_candidate_schema.drift": "synthetic fuel schema",
            "lib/features/fuel_calibration/data/fuel_candidate_database.g.dart": "synthetic generated fuel drift",
            "lib/features/work_sessions/data/work_candidate_schema.drift": "synthetic work schema",
            "lib/features/work_sessions/data/work_candidate_database.g.dart": "synthetic generated work drift",
            "lib/main.dart": "void main() {}\n",
            ".gitignore": ".fvm/\ncoverage/\n__pycache__/\n",
        }
        for name, value in files.items():
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(value)
        sdk = self.root / ".fvm/flutter_sdk/bin/flutter"
        sdk.parent.mkdir(parents=True)
        sdk.write_text("#!/bin/sh\nexit 99\n")
        sdk.chmod(0o700)
        fake = self.outer / "fake tools"
        fake.mkdir()
        fvm = fake / "fvm"
        fvm.write_text(FAKE_FVM)
        fvm.chmod(0o700)
        self.log = self.outer / "commands.jsonl"
        self.env = dict(os.environ, PATH=str(fake) + os.pathsep + os.environ["PATH"],
                        FMS_FIXTURE_LOG=str(self.log), PYTHONDONTWRITEBYTECODE="1")
        for key in ("FMS_FIXTURE_FAIL", "FMS_FIXTURE_DRIFT", "FMS_FIXTURE_DRIFT_SCHEMA", "FMS_FIXTURE_DRIFT_MASTER", "FMS_FIXTURE_DRIFT_INVENTORY", "FMS_FIXTURE_DRIFT_FUEL", "FMS_FIXTURE_DRIFT_WORK"):
            self.env.pop(key, None)
        # Isolate Git identity/config and never write global configuration.
        for key in list(self.env):
            if key.startswith("GIT_"):
                self.env.pop(key)
        self.env.update(GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=os.devnull)
        self.git("init", "-q")
        self.git("add", ".")
        self.git("-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
                 "commit", "-qm", "synthetic baseline")

    def git(self, *args):
        subprocess.run(["git", *args], cwd=self.root, env=self.env,
                       check=True, capture_output=True, timeout=15)

    def invoke(self, *args, extra=None):
        return subprocess.run(["bash", str(self.root / "scripts/verify.sh"), *args],
                              cwd=self.outer, env=dict(self.env, **(extra or {})),
                              text=True, capture_output=True, timeout=60)

    def commands(self):
        return [json.loads(line) for line in self.log.read_text().splitlines()] if self.log.exists() else []

    def test_help_and_invalid_args_execute_no_fvm(self):
        self.assertEqual(self.invoke("--help").returncode, 0)
        self.assertNotEqual(self.invoke("--randomize-seed", "0").returncode, 0)
        self.assertEqual(self.commands(), [])

    def test_external_invocation_exact_sequence_and_seed(self):
        result = self.invoke("--randomize-seed", "42")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        log = self.commands()
        self.assertTrue(all(item["cwd"] == str(self.root) for item in log))
        self.assertEqual([item["args"] for item in log], [
            ["flutter", "--version", "--machine"],
            ["dart", "--version"],
            ["flutter", "pub", "get", "--enforce-lockfile"],
            ["flutter", "gen-l10n"],
            ["dart", "run", "build_runner", "build"],
            ["dart", "format", "--output=none", "--set-exit-if-changed", "lib", "test"],
            ["flutter", "analyze", "--fatal-infos", "--fatal-warnings"],
            ["flutter", "test", "--coverage"],
            ["flutter", "test", "--test-randomize-ordering-seed=42", "--reporter", "expanded"],
        ])
        self.assertIn("LCOV overall: 1/1", result.stdout)

    def test_analyzer_failure_preserves_exit_and_no_tests(self):
        result = self.invoke(extra={"FMS_FIXTURE_FAIL": "1"})
        self.assertEqual(result.returncode, 23, result.stdout + result.stderr)
        log = [item["args"] for item in self.commands()]
        self.assertEqual(log[-1], ["flutter", "analyze", "--fatal-infos", "--fatal-warnings"])
        self.assertFalse(any(args[:2] == ["flutter", "test"] for args in log))

    def test_generator_drift_stops_before_next_stage(self):
        result = self.invoke(extra={"FMS_FIXTURE_DRIFT": "1"})
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.commands()[-1]["args"], ["flutter", "gen-l10n"])
        self.assertTrue((self.root / "lib/l10n/generated/unexpected.dart").exists())
        self.assertIn("Protected drift", result.stderr)

    def test_missing_lockfile_blocks_before_sdk(self):
        (self.root / "pubspec.lock").unlink()
        result = self.invoke()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.commands(), [])
        self.assertIn("pubspec.lock", result.stderr)

    def test_missing_generated_drift_blocks_before_sdk(self):
        (self.root / "lib/core/storage/data/candidate_schema_database.g.dart").unlink()
        result = self.invoke()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.commands(), [])
        self.assertIn("candidate_schema_database.g.dart", result.stderr)

    def test_drift_generator_change_stops_before_format(self):
        result = self.invoke(extra={"FMS_FIXTURE_DRIFT_SCHEMA": "1"})
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.commands()[-1]["args"],
                         ["dart", "run", "build_runner", "build"])
        self.assertEqual(
            (self.root / "lib/core/storage/data/candidate_schema_database.g.dart").read_text(),
            "changed synthetic generated drift")
        self.assertIn("Protected drift", result.stderr)

    def test_missing_generated_master_drift_blocks_before_sdk(self):
        (self.root / "lib/features/master_data/data/master_bundle_database.g.dart").unlink()
        result = self.invoke()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.commands(), [])
        self.assertIn("master_bundle_database.g.dart", result.stderr)

    def test_master_generator_change_stops_before_format(self):
        result = self.invoke(extra={"FMS_FIXTURE_DRIFT_MASTER": "1"})
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.commands()[-1]["args"],
                         ["dart", "run", "build_runner", "build"])
        self.assertEqual(
            (self.root / "lib/features/master_data/data/master_bundle_database.g.dart").read_text(),
            "changed synthetic master drift")
        self.assertIn("Protected drift", result.stderr)

    def test_missing_generated_inventory_drift_blocks_before_sdk(self):
        (self.root / "lib/features/inventory/data/inventory_candidate_database.g.dart").unlink()
        result = self.invoke()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.commands(), [])
        self.assertIn("inventory_candidate_database.g.dart", result.stderr)

    def test_inventory_generator_change_stops_before_format(self):
        result = self.invoke(extra={"FMS_FIXTURE_DRIFT_INVENTORY": "1"})
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.commands()[-1]["args"],
                         ["dart", "run", "build_runner", "build"])
        self.assertEqual(
            (self.root / "lib/features/inventory/data/inventory_candidate_database.g.dart").read_text(),
            "changed synthetic inventory drift")
        self.assertIn("Protected drift", result.stderr)

    def test_missing_generated_fuel_drift_blocks_before_sdk(self):
        (self.root / "lib/features/fuel_calibration/data/fuel_candidate_database.g.dart").unlink()
        result = self.invoke()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.commands(), [])
        self.assertIn("fuel_candidate_database.g.dart", result.stderr)

    def test_fuel_generator_change_stops_before_format(self):
        result = self.invoke(extra={"FMS_FIXTURE_DRIFT_FUEL": "1"})
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.commands()[-1]["args"],
                         ["dart", "run", "build_runner", "build"])
        self.assertEqual(
            (self.root / "lib/features/fuel_calibration/data/fuel_candidate_database.g.dart").read_text(),
            "changed synthetic fuel drift")
        self.assertIn("Protected drift", result.stderr)

    def test_missing_generated_work_drift_blocks_before_sdk(self):
        (self.root / "lib/features/work_sessions/data/work_candidate_database.g.dart").unlink()
        result = self.invoke()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.commands(), [])
        self.assertIn("work_candidate_database.g.dart", result.stderr)

    def test_work_generator_change_stops_before_format(self):
        result = self.invoke(extra={"FMS_FIXTURE_DRIFT_WORK": "1"})
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.commands()[-1]["args"],
                         ["dart", "run", "build_runner", "build"])
        self.assertEqual(
            (self.root / "lib/features/work_sessions/data/work_candidate_database.g.dart").read_text(),
            "changed synthetic work drift")
        self.assertIn("Protected drift", result.stderr)


if __name__ == "__main__":
    unittest.main()
