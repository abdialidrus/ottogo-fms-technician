#!/usr/bin/env python3
"""Local mandatory quality gate. Never provisions SDK, commits or repairs source."""
import argparse
from contextlib import contextmanager
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parent.parent
PROTECTED = (
    ".fvmrc", "pubspec.yaml", "pubspec.lock", "analysis_options.yaml",
    "l10n.yaml", "lib/l10n/app_id.arb", "lib/l10n/app_en.arb",
    "lib/l10n/generated", "lib/app/di/injection.config.dart",
    "lib/core/storage/data/candidate_schema.drift", "lib/core/storage/data/candidate_schema_database.g.dart",
    "lib/features/master_data/data/master_bundle_schema.drift", "lib/features/master_data/data/master_bundle_database.g.dart",
    "lib/features/inventory/data/inventory_candidate_schema.drift", "lib/features/inventory/data/inventory_candidate_database.g.dart",
    "lib/features/fuel_calibration/data/fuel_candidate_schema.drift", "lib/features/fuel_calibration/data/fuel_candidate_database.g.dart",
    "lib/features/work_sessions/data/work_candidate_schema.drift", "lib/features/work_sessions/data/work_candidate_database.g.dart",
)
REQUIRED = (
    ".fvmrc", "pubspec.yaml", "pubspec.lock", "analysis_options.yaml",
    "l10n.yaml", "lib/l10n/app_id.arb", "lib/l10n/app_en.arb",
    "lib/l10n/generated/app_localizations.dart",
    "lib/l10n/generated/app_localizations_id.dart",
    "lib/l10n/generated/app_localizations_en.dart",
    "lib/app/di/injection.config.dart",
    "lib/core/storage/data/candidate_schema.drift", "lib/core/storage/data/candidate_schema_database.g.dart",
    "lib/features/master_data/data/master_bundle_schema.drift", "lib/features/master_data/data/master_bundle_database.g.dart",
    "lib/features/inventory/data/inventory_candidate_schema.drift", "lib/features/inventory/data/inventory_candidate_database.g.dart",
    "lib/features/fuel_calibration/data/fuel_candidate_schema.drift", "lib/features/fuel_calibration/data/fuel_candidate_database.g.dart",
    "lib/features/work_sessions/data/work_candidate_schema.drift", "lib/features/work_sessions/data/work_candidate_database.g.dart",
)


class GateError(Exception):
    pass


def run(*args, capture=False):
    print("+ " + " ".join(args), flush=True)
    return subprocess.run(args, cwd=ROOT, check=True,
                          stdout=subprocess.PIPE if capture else None).stdout


def git(*args):
    return subprocess.check_output(("git", *args), cwd=ROOT)


def parse_args(argv):
    parser = argparse.ArgumentParser(
        description="Verify provisioned FMS checkout without repairing source.",
        allow_abbrev=False)
    parser.add_argument("--randomize-seed", type=seed_value)
    return parser.parse_args(argv)


def seed_value(value):
    if not re.fullmatch(r"[0-9]{1,10}", value) or not 1 <= int(value) <= 2147483647:
        raise argparse.ArgumentTypeError("seed must be an integer from 1 to 2147483647")
    return int(value)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def files_under(relative):
    path = ROOT / relative
    if path.is_symlink():
        raise GateError(f"Symlink in protected path: {relative}")
    if not path.exists():
        return []
    if path.is_file():
        return [path]
    if not path.is_dir():
        raise GateError(f"Unexpected protected entry: {relative}")
    result = []
    for child in sorted(path.rglob("*")):
        if child.is_symlink():
            raise GateError(f"Symlink in protected tree: {child.relative_to(ROOT)}")
        if child.is_file():
            result.append(child)
        elif not child.is_dir():
            raise GateError(f"Unexpected protected entry: {child.relative_to(ROOT)}")
    return result


def snapshot():
    result = {}
    for name in PROTECTED:
        for path in files_under(name):
            if path.resolve() != path:
                raise GateError(f"Symlink ancestor: {path.relative_to(ROOT)}")
            result[path.relative_to(ROOT).as_posix()] = digest(path)
    return result


def protected_baseline():
    for name in REQUIRED:
        path = ROOT / name
        if not path.is_file() or path.is_symlink() or path.stat().st_size == 0:
            raise GateError(f"Provision and commit required input first: {name}")
    if git("status", "--porcelain=v1", "-z", "--untracked-files=all", "--", *PROTECTED):
        raise GateError("Protected inputs dirty; review and commit intentionally first.")
    baseline = snapshot()
    tracked = {os.fsdecode(p) for p in git("ls-files", "-z", "--", *PROTECTED).split(b"\0") if p}
    if set(baseline) != tracked:
        raise GateError("Protected tracked/file inventory differs (including ignored outputs).")
    return baseline


def check_protected(baseline):
    current = snapshot()
    if current != baseline:
        changed = sorted(k for k in baseline.keys() | current.keys()
                         if baseline.get(k) != current.get(k))
        raise GateError("Protected drift; preserve changes for review: " + ", ".join(changed))
    if git("status", "--porcelain=v1", "-z", "--untracked-files=all", "--", *PROTECTED):
        raise GateError("Protected Git state changed; no automatic repair.")


def verify_sdk():
    if not shutil.which("fvm"):
        raise GateError("FVM required; install/provision explicitly per docs/TOOLCHAIN.md.")
    if not os.access(ROOT / ".fvm/flutter_sdk/bin/flutter", os.X_OK):
        raise GateError("Project FVM SDK not provisioned.")
    pin = json.loads((ROOT / ".fvmrc").read_text())["flutter"]
    if not re.fullmatch(r"\d+\.\d+\.\d+", pin):
        raise GateError("Expected an exact Flutter SDK pin.")
    info = json.loads(run("fvm", "flutter", "--version", "--machine", capture=True))
    if info.get("frameworkVersion") != pin:
        raise GateError("Flutter SDK does not match .fvmrc.")
    if info.get("dartSdkVersion") != "3.12.2":
        raise GateError("Bundled Dart SDK differs from the adopted 3.12.2 baseline.")
    run("fvm", "dart", "--version")


def lcov_summary(path):
    """Validate actual line records and compute LH/LF, never hit-frequency sums."""
    if path.is_symlink() or not path.is_file() or not path.stat().st_size:
        raise GateError("Missing, empty or unsafe current LCOV output.")
    records = {}
    source = None
    lines = {}
    totals = {}
    for raw in path.read_text(encoding="utf-8").splitlines():
        if raw.startswith("TN:") and source is None:
            continue
        if raw.startswith("SF:") and source is None:
            value = raw[3:]
            candidate = Path(value)
            if not candidate.is_absolute():
                candidate = ROOT / candidate
            candidate = candidate.resolve()
            try:
                source = candidate.relative_to(ROOT / "lib").as_posix()
            except ValueError as exc:
                raise GateError("LCOV source outside lib.") from exc
            if not candidate.is_file() or candidate.suffix != ".dart" or source in records:
                raise GateError("Invalid or duplicate LCOV source.")
            lines, totals = {}, {}
        elif raw.startswith("DA:") and source is not None:
            parts = raw[3:].split(",")
            if (len(parts) not in (2, 3) or
                    any(not re.fullmatch(r"\d+", x) for x in parts[:2])):
                raise GateError("Malformed LCOV DA record.")
            number, hits = map(int, parts[:2])
            if number < 1 or number in lines:
                raise GateError("Invalid or duplicate LCOV line.")
            lines[number] = hits
        elif raw.startswith(("LF:", "LH:")) and source is not None:
            key, value = raw.split(":", 1)
            if key in totals or not re.fullmatch(r"\d+", value):
                raise GateError("Malformed or duplicate LCOV total.")
            totals[key] = int(value)
        elif raw == "end_of_record" and source is not None:
            found, hit = len(lines), sum(n > 0 for n in lines.values())
            if totals != {"LF": found, "LH": hit}:
                raise GateError("LCOV LH/LF inconsistent with DA records.")
            records[source] = (hit, found)
            source = None
        elif source is not None and raw.startswith(("FN:", "FNDA:", "FNF:", "FNH:",
                                                     "BRDA:", "BRF:", "BRH:")):
            # Non-line metadata is not used in line coverage.
            continue
        elif raw:
            raise GateError("Unexpected LCOV record.")
    if source is not None or not records or sum(v[1] for v in records.values()) == 0:
        raise GateError("Incomplete LCOV or zero denominator.")
    def generated(name):
        return name.startswith("l10n/generated/") or name.endswith(
            (".config.dart", ".g.dart", ".freezed.dart"))
    for label, selected in (
        ("overall", records),
        ("handwritten", {k: v for k, v in records.items() if not generated(k)}),
        ("generated", {k: v for k, v in records.items() if generated(k)}),
    ):
        hit = sum(v[0] for v in selected.values())
        found = sum(v[1] for v in selected.values())
        ratio = f"{100 * hit / found:.2f}%" if found else "N/A"
        print(f"LCOV {label}: {hit}/{found} ({ratio})")
    absent = sorted(p.relative_to(ROOT / "lib").as_posix()
                    for p in (ROOT / "lib").rglob("*.dart")
                    if p.relative_to(ROOT / "lib").as_posix() not in records)
    print("lib sources without LCOV records (not included in denominator):")
    for name in absent:
        print("  " + name)
    return records


class CoverageRun:
    """Keep old evidence; preserve invalid/new evidence on failed gate."""
    def __init__(self):
        self.path = ROOT / "coverage/lcov.info"
        self.backup = None
        self.prepared = False

    def prepare(self):
        directory = self.path.parent
        if directory.is_symlink() or self.path.is_symlink():
            raise GateError("Refusing symlink coverage path.")
        directory.mkdir(exist_ok=True)
        if self.path.exists() and not self.path.is_file():
            raise GateError("Expected coverage file, not directory.")
        self.backup = Path(tempfile.mkdtemp(prefix="verify-evidence-", dir=directory))
        if self.path.exists():
            self.path.rename(self.backup / "previous.info")
        self.prepared = True
        print("Coverage evidence directory:", self.backup.relative_to(ROOT))

    def recover(self):
        if not self.prepared or self.backup is None:
            return
        if self.path.exists() or self.path.is_symlink():
            self.path.rename(self.backup / "failed-current.info")
        old = self.backup / "previous.info"
        if old.exists():
            old.rename(self.path)


def verify(seed):
    if Path(os.fsdecode(git("rev-parse", "--show-toplevel")).strip()).resolve() != ROOT:
        raise GateError("Expected repository root.")
    baseline = protected_baseline()
    verify_sdk()
    check_protected(baseline)
    coverage = CoverageRun()
    def stage(*args):
        try:
            run(*args)
        except subprocess.CalledProcessError:
            try:
                check_protected(baseline)
            except (GateError, OSError, subprocess.CalledProcessError) as drift:
                print(f"Additional protected-state check failed: {drift}", file=sys.stderr)
            raise
        check_protected(baseline)
    try:
        stage("fvm", "flutter", "pub", "get", "--enforce-lockfile")
        stage("fvm", "flutter", "gen-l10n")
        stage("fvm", "dart", "run", "build_runner", "build")
        stage("fvm", "dart", "format", "--output=none", "--set-exit-if-changed", "lib", "test")
        stage("fvm", "flutter", "analyze", "--fatal-infos", "--fatal-warnings")
        coverage.prepare()
        stage("fvm", "flutter", "test", "--coverage")
        lcov_summary(coverage.path)
        if seed is not None:
            # Keep normal-suite evidence separate even if the runner emits
            # a coverage artifact unexpectedly during the additional run.
            normal = coverage.backup / "normal.info"
            shutil.copyfile(coverage.path, normal)
            stage("fvm", "flutter", "test",
                  f"--test-randomize-ordering-seed={seed}", "--reporter", "expanded")
            if coverage.path.is_symlink() or not coverage.path.is_file() or digest(coverage.path) != digest(normal):
                raise GateError("Randomized run modified normal-suite coverage.")
        stage("git", "diff", "--check")
        stage("git", "diff", "--cached", "--check")
    except BaseException:
        try:
            coverage.recover()
        except OSError as exc:
            print(f"Coverage recovery failed; preserve evidence: {exc}", file=sys.stderr)
        raise
    print("PASS: mandatory local verification; native build/runtime acceptance separate.")


@contextmanager
def verification_lock():
    # Shared by both entrypoints. Manual writers remain outside this lock.
    path = Path(os.fsdecode(git("rev-parse", "--git-path", "fms-local-verify.lock")).strip())
    lock = path if path.is_absolute() else ROOT / path
    lock.mkdir()
    try:
        yield
    finally:
        try:
            lock.rmdir()
        except OSError as exc:
            print(f"Lock cleanup failed: {exc}", file=sys.stderr)


def main(argv=None):
    args = parse_args(argv)
    try:
        with verification_lock():
            verify(args.randomize_seed)
        return 0
    except subprocess.CalledProcessError as exc:
        print(f"FAILED command (exit {exc.returncode}); outputs preserved.", file=sys.stderr)
        return exc.returncode if exc.returncode > 0 else 128 - exc.returncode
    except (GateError, OSError, ValueError, KeyError) as exc:
        print(f"FAILED: {exc}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        return 130


if __name__ == "__main__":
    sys.exit(main())
