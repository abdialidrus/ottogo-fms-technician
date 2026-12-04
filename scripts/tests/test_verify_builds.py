"""Synthetic native validator fixtures. No real FVM/Android SDK/Xcode."""
import contextlib
import io
import json
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import verify as quality
import verify_builds as native


IDENTITY = {"developmentId": "id.synthetic.dev", "productionId": "id.synthetic.prod",
            "developmentLabel": "Synthetic Dev"}


class NativeFixtures(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="native fixture ")
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        root_patch = patch.object(quality, "ROOT", self.root)
        root_patch.start()
        self.addCleanup(root_patch.stop)

    def apk(self):
        path = self.root / "synthetic.apk"
        with zipfile.ZipFile(path, "w") as archive:
            archive.writestr("AndroidManifest.xml", b"synthetic")
            archive.writestr("classes.dex", b"synthetic")
        return path

    def test_cli_and_fixed_build_commands(self):
        self.assertEqual(native.args_for([]).platform, "all")
        self.assertEqual(native.args_for(["--platform", "ios"]).platform, "ios")
        for args in [["--platform", "production"], ["--randomize-seed", "0"],
                     ["--plat", "android"], ["--release"]]:
            with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
                native.args_for(args)
        for name in ("android", "ios"):
            command = native.build_command(name)
            self.assertIn("--debug", command)
            self.assertIn("--no-pub", command)
            self.assertIn("development", command)
            self.assertIn("lib/main_development.dart", command)
            self.assertIn("--dart-define=FMS_API_BASE_URL=https://dev.example.invalid/api/", command)
            self.assertNotIn("--release", command)
        self.assertIn("--simulator", native.build_command("ios"))
        self.assertIn("--no-codesign", native.build_command("ios"))

    def test_requires_reviewed_identity(self):
        path = self.root / native.IDENTITIES
        path.parent.mkdir()
        with self.assertRaises(quality.GateError):
            native.load_identities(("android",))
        for invalid in [
            dict(IDENTITY, developmentId="com.example.placeholder"),
            dict(IDENTITY, developmentId=IDENTITY["productionId"]),
            dict(IDENTITY, developmentLabel=" "),
        ]:
            path.write_text(json.dumps({"android": invalid}))
            with self.assertRaises(quality.GateError):
                native.load_identities(("android",))
        path.write_text(json.dumps({"android": IDENTITY}))
        self.assertEqual(native.load_identities(("android",)), {"android": IDENTITY})

    def test_android_preflight_does_not_require_xcode(self):
        manifest = self.root / "android/app/src/main/AndroidManifest.xml"
        manifest.parent.mkdir(parents=True)
        manifest.write_text("synthetic")
        with patch.object(native, "load_identities", return_value={"android": IDENTITY}), \
                patch.object(native, "select_aapt", return_value="/synthetic/aapt"), \
                patch.object(quality, "run") as run, \
                patch.object(native.platform, "system", return_value="Linux"):
            _, inspectors = native.preflight(("android",))
            self.assertEqual(inspectors, {"android": "/synthetic/aapt"})
            run.assert_not_called()

    def test_ios_preflight_does_not_require_android_sdk(self):
        scheme = self.root / "ios/Runner.xcodeproj/xcshareddata/xcschemes/development.xcscheme"
        scheme.parent.mkdir(parents=True)
        scheme.write_text("synthetic")
        tool = self.root / "vtool"
        tool.write_text("synthetic")
        tool.chmod(0o700)
        with patch.object(native, "load_identities", return_value={"ios": IDENTITY}), \
                patch.object(native, "select_aapt") as aapt, \
                patch.object(native.platform, "system", return_value="Darwin"), \
                patch.object(native.shutil, "which", return_value="/synthetic/tool"), \
                patch.object(quality, "run", side_effect=[None, os.fsencode(tool) + b"\n"]):
            _, inspectors = native.preflight(("ios",))
            self.assertEqual(inspectors, {"ios": str(tool)})
            aapt.assert_not_called()

    def test_ios_rejected_on_non_mac(self):
        with patch.object(native.platform, "system", return_value="Linux"):
            with self.assertRaises(quality.GateError):
                native.preflight(("ios",))

    def test_apk_identity_and_debug_metadata(self):
        path = self.apk()
        output = ("package: name='id.synthetic.dev' versionCode='1'\n"
                  "application-label:'Synthetic Dev'\napplication-debuggable\n")
        with patch.object(quality, "run", return_value=output.encode()):
            native.validate_apk(path, IDENTITY, "fake-aapt")
        for invalid in [output.replace("id.synthetic.dev", "id.synthetic.prod"),
                        output.replace("Synthetic Dev", "Production"),
                        output.replace("application-debuggable\n", "")]:
            with patch.object(quality, "run", return_value=invalid.encode()):
                with self.assertRaises(quality.GateError):
                    native.validate_apk(path, IDENTITY, "fake-aapt")

    def test_apk_missing_or_malformed(self):
        path = self.root / "missing.apk"
        with self.assertRaises(quality.GateError):
            native.validate_apk(path, IDENTITY, "fake-aapt")
        path.write_bytes(b"not zip")
        with self.assertRaises(zipfile.BadZipFile):
            native.validate_apk(path, IDENTITY, "fake-aapt")
        with zipfile.ZipFile(path, "w") as archive:
            archive.writestr("AndroidManifest.xml", b"synthetic")
        with self.assertRaises(quality.GateError):
            native.validate_apk(path, IDENTITY, "fake-aapt")

    def test_ios_metadata_and_executable(self):
        path = self.root / "Runner.app"
        path.mkdir()
        data = {"CFBundleIdentifier": "id.synthetic.dev", "CFBundleDisplayName": "Synthetic Dev",
                "CFBundlePackageType": "APPL", "CFBundleSupportedPlatforms": ["iPhoneSimulator"],
                "DTPlatformName": "iphonesimulator", "CFBundleExecutable": "Runner"}
        binary = path / "Runner"
        binary.write_bytes(b"synthetic")
        binary.chmod(0o700)
        (path / "Info.plist").write_bytes(plistlib.dumps(data))
        with patch.object(quality, "run", return_value=b"    platform IOSSIMULATOR\n"):
            native.validate_ios(path, IDENTITY, "fake-vtool")
        for bad in [b"platform IOS\n", b"platform IOSSIMULATOR\nplatform IOS\n", b""]:
            with patch.object(quality, "run", return_value=bad):
                with self.assertRaises(quality.GateError):
                    native.validate_ios(path, IDENTITY, "fake-vtool")
        for update in [{"CFBundleIdentifier": "id.synthetic.prod"},
                       {"CFBundleExecutable": "../outside"}, {"DTPlatformName": "iphoneos"}]:
            (path / "Info.plist").write_bytes(plistlib.dumps(dict(data, **update)))
            with self.assertRaises(quality.GateError):
                native.validate_ios(path, IDENTITY, "fake-vtool")

    def test_artifact_backup_and_recovery(self):
        artifact = native.Artifact("android")
        artifact.path.parent.mkdir(parents=True)
        artifact.path.write_bytes(b"old")
        artifact.prepare()
        self.assertFalse(artifact.path.exists())
        artifact.path.write_bytes(b"bad")
        artifact.recover()
        self.assertEqual(artifact.path.read_bytes(), b"old")
        self.assertEqual((artifact.backup / "failed-current").read_bytes(), b"bad")

    def test_failed_backup_does_not_displace_original(self):
        artifact = native.Artifact("android")
        artifact.path.parent.mkdir(parents=True)
        artifact.path.write_bytes(b"old")
        with patch.object(Path, "rename", side_effect=OSError("synthetic")):
            with self.assertRaises(OSError):
                artifact.prepare()
        artifact.recover()
        self.assertEqual(artifact.path.read_bytes(), b"old")

    def test_native_lock_inventory_ignores_cache_but_not_known_locks(self):
        for name in ["ios/Podfile.lock", "ios/Runner.xcworkspace/xcshareddata/swiftpm/Package.resolved",
                     "ios/Pods/Podfile.lock", "android/gradle/dependency-locks/a.lockfile",
                     "android/.gradle/gradle.lockfile"]:
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("synthetic")
        self.assertEqual(native.native_lock_paths(("android", "ios")), {
            "ios/Podfile.lock", "ios/Runner.xcworkspace/xcshareddata/swiftpm/Package.resolved",
            "android/gradle/dependency-locks/a.lockfile",
        })

    def test_quality_failure_prevents_any_build(self):
        with patch.object(native, "preflight", return_value=({"android": IDENTITY}, {"android": "fake"})), \
                patch.object(native, "native_snapshot", return_value={}), \
                patch.object(quality, "protected_baseline", return_value={}), \
                patch.object(quality, "check_protected"), \
                patch.object(quality, "verify", side_effect=subprocess.CalledProcessError(23, ["fake"])) as verify, \
                patch.object(quality, "run") as run:
            with self.assertRaises(subprocess.CalledProcessError) as failure:
                native.verify_builds(("android",), None)
            self.assertEqual(failure.exception.returncode, 23)
            verify.assert_called_once_with(None)
            run.assert_not_called()

    def test_all_builds_use_quality_once_and_fixed_order(self):
        log = []
        def build(*command):
            log.append(command)
            name = "android" if command[3] == "apk" else "ios"
            path = self.root / native.ARTIFACTS[name]
            if name == "android":
                path.write_bytes(b"synthetic")
            else:
                path.mkdir()
        with patch.object(native, "preflight", return_value=(
                    {"android": IDENTITY, "ios": IDENTITY}, {"android": "fake", "ios": "fake"})), \
                patch.object(native, "native_snapshot", return_value={}), \
                patch.object(quality, "protected_baseline", return_value={}), \
                patch.object(quality, "check_protected"), \
                patch.object(quality, "verify", side_effect=lambda seed: log.append(("quality", seed))) as verify, \
                patch.object(quality, "run", side_effect=build), \
                patch.object(native, "validate_apk") as apk, \
                patch.object(native, "validate_ios") as ios:
            native.verify_builds(("android", "ios"), 42)
            verify.assert_called_once_with(42)
            self.assertEqual(log, [("quality", 42), native.build_command("android"),
                                   native.build_command("ios")])
            apk.assert_called_once()
            ios.assert_called_once()

    def test_native_drift_after_build_rejects_artifact(self):
        artifact = native.Artifact("android")
        artifact.path.parent.mkdir(parents=True)
        artifact.path.write_bytes(b"old")
        def build(*args):
            artifact.path.write_bytes(b"new")
        with patch.object(native, "preflight", return_value=({"android": IDENTITY}, {"android": "fake"})), \
                patch.object(native, "native_snapshot", side_effect=[{}, {}, {"ios/Podfile.lock": ("changed", 0)}]), \
                patch.object(quality, "protected_baseline", return_value={}), \
                patch.object(quality, "check_protected"), \
                patch.object(quality, "verify"), \
                patch.object(quality, "run", side_effect=build), \
                patch.object(native, "validate_apk") as validate:
            # Diagnostic resnapshot should retain the original drift failure.
            with patch.object(native, "check_native", side_effect=[None, quality.GateError("drift"), quality.GateError("drift")]):
                with self.assertRaises(quality.GateError):
                    native.verify_builds(("android",), None)
            validate.assert_not_called()
            self.assertEqual(artifact.path.read_bytes(), b"old")
            evidence = list(artifact.path.parent.glob("native-evidence-*/failed-current"))
            self.assertEqual(len(evidence), 1)
            self.assertEqual(evidence[0].read_bytes(), b"new")


if __name__ == "__main__":
    unittest.main()
