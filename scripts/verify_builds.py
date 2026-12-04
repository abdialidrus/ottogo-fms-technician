#!/usr/bin/env python3
"""Development-only native build gate; requires reviewed native provisioning."""
import argparse
import json
import os
from pathlib import Path
import platform
import plistlib
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import zipfile

import verify as quality

IDENTITIES = "scripts/native-build-identities.json"
ARTIFACTS = {
    "android": "build/app/outputs/flutter-apk/app-development-debug.apk",
    "ios": "build/ios/iphonesimulator/Runner.app",
}
BASE_ARGS = (
    "--debug", "--no-pub", "--flavor", "development",
    "--target", "lib/main_development.dart",
    "--dart-define=FMS_API_BASE_URL=https://dev.example.invalid/api/",
)
# Avoid traversing generated dependency/cache trees. Track known native lock
# inventory independently from Git, including ignored files.
SKIP_DIRS = {".gradle", ".cxx", "build", "Pods", ".symlinks", "ephemeral",
             "xcuserdata", "DerivedData"}
LOCK_NAMES = {"Podfile.lock", "Package.resolved", "gradle.lockfile",
              "verification-metadata.xml"}


def args_for(argv):
    parser = argparse.ArgumentParser(
        description="Verify and build development debug targets only.",
        allow_abbrev=False)
    parser.add_argument("--platform", choices=("all", "android", "ios"), default="all")
    parser.add_argument("--randomize-seed", type=quality.seed_value)
    return parser.parse_args(argv)


def root_path(relative):
    return quality.ROOT / relative


def assert_safe_path(path):
    if path.resolve() != path:
        raise quality.GateError(f"Symlink ancestor or path: {path.relative_to(quality.ROOT)}")
    for parent in (path, *path.parents):
        if parent == quality.ROOT:
            break
        if parent.is_symlink():
            raise quality.GateError("Symlink in native/evidence path.")


def load_identities(selected):
    path = root_path(IDENTITIES)
    assert_safe_path(path)
    if not path.is_file():
        raise quality.GateError("Provision and commit reviewed native-build-identities.json first.")
    value = json.loads(path.read_text())
    if not isinstance(value, dict) or not set(selected).issubset(value):
        raise quality.GateError("Missing selected native identity configuration.")
    result = {}
    for name in selected:
        config = value[name]
        if not isinstance(config, dict) or set(config) != {
            "developmentId", "productionId", "developmentLabel"
        }:
            raise quality.GateError("Invalid native identity schema.")
        dev, prod, label = (config[k] for k in
                            ("developmentId", "productionId", "developmentLabel"))
        pattern = (r"[A-Za-z][A-Za-z0-9_]*(?:\.[A-Za-z][A-Za-z0-9_]*)+"
                   if name == "android" else r"[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+")
        if (not isinstance(dev, str) or not isinstance(prod, str) or
                not re.fullmatch(pattern, dev) or not re.fullmatch(pattern, prod) or
                dev.lower() == prod.lower() or
                any(part in (dev + "." + prod).lower().split(".")
                    for part in ("invalid", "placeholder", "example")) or
                not isinstance(label, str) or not label.strip() or
                label != label.strip() or len(label) > 100 or
                any(ord(c) < 32 or ord(c) == 127 for c in label)):
            raise quality.GateError("Native development/production identities must be reviewed and distinct.")
        result[name] = config
    return result


def native_paths(selected):
    return (*selected, IDENTITIES)


def native_lock_paths(selected):
    result = set()
    for name in selected:
        for current, dirs, files in os.walk(root_path(name), followlinks=False):
            dirs[:] = [d for d in dirs if d not in SKIP_DIRS and
                       not (Path(current) / d).is_symlink()]
            for file in files:
                path = Path(current) / file
                if file in LOCK_NAMES or (
                    file.endswith(".lockfile") and "dependency-locks" in path.parts
                ):
                    result.add(path.relative_to(quality.ROOT).as_posix())
    return result


def native_snapshot(selected):
    paths = native_paths(selected)
    if quality.git("status", "--porcelain=v1", "-z", "--untracked-files=all", "--", *paths):
        raise quality.GateError("Selected native files/configuration dirty; review changes.")
    tracked = {os.fsdecode(p) for p in
               quality.git("ls-files", "-z", "--", *paths).split(b"\0") if p}
    if IDENTITIES not in tracked:
        raise quality.GateError("Native identity configuration must be tracked.")
    for name in selected:
        if not any(p.startswith(name + "/") for p in tracked):
            raise quality.GateError(f"Native source not provisioned/tracked: {name}")
    result = {}
    for name in sorted(tracked | native_lock_paths(selected)):
        path = root_path(name)
        assert_safe_path(path)
        if not path.is_file():
            raise quality.GateError(f"Missing or unsafe native file: {name}")
        result[name] = (quality.digest(path), stat.S_IMODE(path.stat().st_mode))
    return result


def check_native(selected, baseline):
    current = native_snapshot(selected)
    if current != baseline:
        changed = sorted(k for k in current.keys() | baseline.keys()
                         if current.get(k) != baseline.get(k))
        raise quality.GateError("Native content/inventory drift: " + ", ".join(changed))


def select_aapt():
    roots = [Path(os.environ[k]).expanduser().resolve()
             for k in ("ANDROID_SDK_ROOT", "ANDROID_HOME") if os.environ.get(k)]
    if not roots:
        raise quality.GateError("Set ANDROID_HOME or ANDROID_SDK_ROOT explicitly.")
    if len(set(roots)) != 1:
        raise quality.GateError("Android SDK environment paths disagree.")
    tools = roots[0] / "build-tools"
    candidates = []
    if tools.is_dir():
        for folder in tools.iterdir():
            if re.fullmatch(r"\d+\.\d+\.\d+", folder.name):
                executable = folder / "aapt"
                if executable.is_file() and os.access(executable, os.X_OK):
                    candidates.append((tuple(map(int, folder.name.split("."))), executable))
    if not candidates:
        raise quality.GateError("Install Android SDK build-tools with aapt explicitly.")
    return str(max(candidates)[1])


def preflight(selected):
    if "ios" in selected and platform.system() != "Darwin":
        raise quality.GateError("iOS simulator build requires macOS; use --platform android.")
    identities = load_identities(selected)
    inspectors = {}
    if "android" in selected:
        if not root_path("android/app/src/main/AndroidManifest.xml").is_file():
            raise quality.GateError("Generate/review native Android source first.")
        inspectors["android"] = select_aapt()
    if "ios" in selected:
        scheme = root_path("ios/Runner.xcodeproj/xcshareddata/xcschemes/development.xcscheme")
        if not scheme.is_file():
            raise quality.GateError("Provision the shared development iOS scheme first.")
        if not shutil.which("xcodebuild") or not shutil.which("xcrun"):
            raise quality.GateError("Xcode CLI tools required for iOS only.")
        quality.run("xcodebuild", "-version")
        tool = os.fsdecode(quality.run("xcrun", "--sdk", "iphonesimulator",
                                      "--find", "vtool", capture=True)).strip()
        if not tool or not os.access(tool, os.X_OK):
            raise quality.GateError("Simulator vtool inspector unavailable.")
        inspectors["ios"] = tool
    return identities, inspectors


class Artifact:
    """Backup only the exact expected output; never clean the build tree."""
    def __init__(self, name):
        self.path = root_path(ARTIFACTS[name])
        self.backup = None
        self.prepared = False

    def prepare(self):
        assert_safe_path(self.path)
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self.backup = Path(tempfile.mkdtemp(prefix="native-evidence-", dir=self.path.parent))
        if self.path.exists():
            self.path.rename(self.backup / "previous")
        self.prepared = True
        print("Native evidence directory:", self.backup.relative_to(quality.ROOT), flush=True)

    def recover(self):
        if not self.prepared:
            return
        assert_safe_path(self.path.parent)
        assert_safe_path(self.backup)
        if self.path.exists() or self.path.is_symlink():
            self.path.rename(self.backup / "failed-current")
        previous = self.backup / "previous"
        if previous.exists():
            previous.rename(self.path)


def validate_apk(path, expected, inspector):
    assert_safe_path(path)
    if not path.is_file() or not path.stat().st_size:
        raise quality.GateError("Fresh Android APK missing.")
    with zipfile.ZipFile(path) as archive:
        names = archive.namelist()
        if (len(set(names)) != len(names) or "AndroidManifest.xml" not in names or
                not any(re.fullmatch(r"classes(?:\d+)?\.dex", n) for n in names) or
                archive.testzip() is not None):
            raise quality.GateError("Invalid APK archive or missing manifest/dex.")
    output = quality.run(inspector, "dump", "badging", str(path), capture=True).decode("utf-8")
    package = re.findall(r"^package: name='([^']+)'", output, re.MULTILINE)
    label = re.findall(r"^application-label:'([^']*)'$", output, re.MULTILINE)
    if (package != [expected["developmentId"]] or
            label != [expected["developmentLabel"]] or
            not re.search(r"^application-debuggable\s*$", output, re.MULTILINE)):
        raise quality.GateError("APK identity, default label or debuggable metadata mismatch.")
    print("Android debug APK archive and identity validated.")


def validate_ios(path, expected, inspector):
    assert_safe_path(path)
    info = path / "Info.plist"
    assert_safe_path(info)
    if not path.is_dir() or not info.is_file():
        raise quality.GateError("Fresh iOS simulator app/Info.plist missing.")
    with info.open("rb") as handle:
        data = plistlib.load(handle)
    executable = data.get("CFBundleExecutable")
    if (data.get("CFBundleIdentifier") != expected["developmentId"] or
            data.get("CFBundleDisplayName", data.get("CFBundleName")) != expected["developmentLabel"] or
            data.get("CFBundlePackageType") != "APPL" or
            data.get("CFBundleSupportedPlatforms") != ["iPhoneSimulator"] or
            data.get("DTPlatformName") != "iphonesimulator" or
            not isinstance(executable, str) or
            not re.fullmatch(r"[A-Za-z0-9_.-]+", executable) or executable in (".", "..")):
        raise quality.GateError("iOS app identity or simulator metadata mismatch.")
    binary = path / executable
    assert_safe_path(binary)
    if not binary.is_file() or not os.access(binary, os.X_OK) or not binary.stat().st_size:
        raise quality.GateError("iOS app executable missing or not executable.")
    output = quality.run(inspector, "-show-build", str(binary), capture=True).decode("utf-8")
    platforms = re.findall(r"^\s*platform\s+(\S+)\s*$", output, re.MULTILINE)
    if not platforms or any(p != "IOSSIMULATOR" for p in platforms):
        raise quality.GateError("Mach-O platform is not exclusively iOS simulator.")
    print("iOS simulator app identity and executable metadata validated.")


def build_command(name):
    if name == "android":
        return ("fvm", "flutter", "build", "apk", *BASE_ARGS)
    return ("fvm", "flutter", "build", "ios", "--simulator", "--no-codesign", *BASE_ARGS)


def verify_builds(selected, seed):
    identities, inspectors = preflight(selected)
    native = native_snapshot(selected)
    protected = quality.protected_baseline()

    def check():
        quality.check_protected(protected)
        check_native(selected, native)

    def diagnostics():
        try:
            check()
        except (quality.GateError, OSError, subprocess.CalledProcessError) as exc:
            print(f"Additional integrity check: {exc}", file=sys.stderr)

    try:
        # Reuse the exact mandatory gate once while holding the same shared lock.
        quality.verify(seed)
        check()
    except BaseException:
        diagnostics()
        raise
    for name in selected:
        artifact = Artifact(name)
        try:
            artifact.prepare()
            quality.run(*build_command(name))
            check()
            validator = validate_apk if name == "android" else validate_ios
            validator(artifact.path, identities[name], inspectors[name])
            check()
        except BaseException:
            diagnostics()
            try:
                artifact.recover()
            except (quality.GateError, OSError) as exc:
                print(f"Artifact recovery failed; preserve evidence: {exc}", file=sys.stderr)
            raise
    print("PASS: requested development debug builds; runtime acceptance separate.")


def main(argv=None):
    args = args_for(argv)
    selected = ("android", "ios") if args.platform == "all" else (args.platform,)
    try:
        with quality.verification_lock():
            verify_builds(selected, args.randomize_seed)
        return 0
    except subprocess.CalledProcessError as exc:
        print(f"FAILED command (exit {exc.returncode}); outputs preserved.", file=sys.stderr)
        return exc.returncode if exc.returncode > 0 else 128 - exc.returncode
    except (quality.GateError, OSError, ValueError, KeyError, TypeError,
            zipfile.BadZipFile, plistlib.InvalidFileException) as exc:
        print(f"FAILED: {exc}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        return 130


if __name__ == "__main__":
    sys.exit(main())
