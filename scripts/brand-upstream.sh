#!/usr/bin/env bash
set -euo pipefail

APP_DIR="\${1:?Usage: brand-upstream.sh <path-to-V2rayNG-project>}"
GRADLE_FILE="$APP_DIR/app/build.gradle.kts"
STRINGS_DIR="$APP_DIR/app/src/main/res"

test -f "$GRADLE_FILE"
test -d "$STRINGS_DIR"

python3 - "$GRADLE_FILE" "$STRINGS_DIR" <<'PY'
from pathlib import Path
import re
import sys

gradle = Path(sys.argv[1])
strings_dir = Path(sys.argv[2])
text = gradle.read_text(encoding="utf-8")

text, app_count = re.subn(
    r'applicationId\s*=\s*"com\.v2ray\.ang"',
    'applicationId = "com.lightspeed.lightx"',
    text,
    count=1,
)
if app_count != 1:
    raise SystemExit("Could not safely locate upstream applicationId.")

text, version_count = re.subn(
    r'versionName\s*=\s*"[^"]+"',
    'versionName = "1.0.0"',
    text,
    count=1,
)
if version_count != 1:
    raise SystemExit("Could not safely locate upstream versionName.")

text, output_count = re.subn(
    r'"v2rayNG_\$\{versionName\}',
    '"LightX_\${versionName}',
    text,
    count=1,
)
if output_count != 1:
    raise SystemExit("Could not safely locate upstream APK output naming.")

gradle.write_text(text, encoding="utf-8")

default_strings = strings_dir / "values" / "strings.xml"
if not default_strings.is_file():
    raise SystemExit("Upstream default strings.xml not found.")

for file in strings_dir.glob("values*/strings.xml"):
    content = file.read_text(encoding="utf-8")
    content, count = re.subn(
        r'(<string\s+name="app_name"[^>]*>).*?(</string>)',
        r'\1LightX VPN\2',
        content,
        count=1,
        flags=re.DOTALL,
    )
    if count:
        file.write_text(content, encoding="utf-8")

if "LightX VPN" not in default_strings.read_text(encoding="utf-8"):
    raise SystemExit("App label branding was not applied.")
print("Applied LightX application ID, version, APK name and app label.")
PY
