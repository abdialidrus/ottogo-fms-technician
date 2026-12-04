#!/usr/bin/env bash
# Generate native platform templates locally without running tests/builds.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ -e android ] || [ -L android ] || [ -e ios ] || [ -L ios ]; then
  echo "Native directories already exist; refusing to overwrite." >&2
  exit 1
fi
# Require a provisioned project SDK; never install/upgrade or use global Flutter.
command -v fvm >/dev/null || { echo "FVM is required." >&2; exit 1; }
command -v python3 >/dev/null || { echo "Python 3 is required." >&2; exit 1; }
if [ ! -x .fvm/flutter_sdk/bin/flutter ]; then
  echo "Project SDK is not provisioned. Follow docs/TOOLCHAIN.md." >&2
  exit 1
fi
expected="$(python3 -c 'import json; print(json.load(open(".fvmrc"))["flutter"])')"
actual="$(fvm flutter --version --machine | python3 -c 'import json, sys; print(json.load(sys.stdin)["frameworkVersion"])')"
if [ "$actual" != "$expected" ]; then
  echo "Pinned Flutter SDK mismatch; refusing to generate native templates." >&2
  exit 1
fi
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fvm flutter create --no-pub --platforms=android,ios --org id.ottogo --project-name ottogo_fms_technician "$tmp/ottogo_fms_technician"
python3 - "$tmp/ottogo_fms_technician" <<'PY'
import pathlib, sys, xml.etree.ElementTree as ET, plistlib, shutil
root = pathlib.Path(sys.argv[1])
manifest = root / 'android/app/src/main/AndroidManifest.xml'
text = manifest.read_text()
text = text.replace('<application', '<uses-permission android:name="android.permission.CAMERA" />\n    <uses-permission android:name="android.permission.INTERNET" />\n    <application android:allowBackup="false"', 1)
manifest.write_text(text)
ET.register_namespace('android', 'http://schemas.android.com/apk/res/android')
xml = ET.parse(manifest)
ns = '{http://schemas.android.com/apk/res/android}'
activity = next((a for a in xml.getroot().findall('./application/activity')
                 if a.get(ns + 'name') == '.MainActivity'), None)
if activity is None:
    raise RuntimeError('Generated MainActivity not found; review Flutter template.')
activity.set(ns + 'screenOrientation', 'portrait')
xml.write(manifest, encoding='utf-8', xml_declaration=True)
plist = root / 'ios/Runner/Info.plist'
with plist.open('rb') as f:
    data = plistlib.load(f)
data['NSCameraUsageDescription'] = 'Scan label perangkat untuk pencatatan pekerjaan teknisi.'
# Portrait-first compatibility preference; modern iPadOS may ignore fullscreen/lock.
data['UISupportedInterfaceOrientations'] = ['UIInterfaceOrientationPortrait']
data['UISupportedInterfaceOrientations~ipad'] = ['UIInterfaceOrientationPortrait']
data['UIRequiresFullScreen'] = True
with plist.open('wb') as f:
    plistlib.dump(data, f, sort_keys=False)
for name in ('android', 'ios'):
    shutil.copytree(root / name, pathlib.Path(name))
PY
echo "Native templates generated. Review native identifiers, flavors, signing, backups, plugin requirements and permissions before committing. No native builds or dependency resolution executed by this script."
