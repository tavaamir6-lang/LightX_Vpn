#!/usr/bin/env bash
set -euo pipefail

APP_DIR="${1:?Usage: brand-upstream.sh <path-to-V2rayNG-project>}"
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
    '"LightX_${versionName}',
    text,
    count=1,
)
if output_count != 1:
    raise SystemExit("Could not safely locate upstream APK output naming.")

gradle.write_text(text, encoding="utf-8")

# Keep only Persian and English locale resources. Preserve non-locale
# Android resource qualifiers such as values-night and values-v31.
import shutil
locale_pattern = re.compile(
    r"values-(?:[a-z]{2,3}(?:-r[A-Z]{2})?|b\\+[A-Za-z0-9+]+)$"
)
for locale_dir in strings_dir.glob("values-*"):
    if not locale_dir.is_dir() or not locale_pattern.fullmatch(locale_dir.name):
        continue
    locale = locale_dir.name.removeprefix("values-")
    if not (locale == "fa" or locale.startswith(("fa-r", "fa+"))
            or locale == "en" or locale.startswith(("en-r", "en+"))):
        shutil.rmtree(locale_dir)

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

theme_file = strings_dir.parent / "java" / "com" / "v2ray" / "ang" / "ui" / "mobile" / "compose" / "Theme.kt"
if not theme_file.is_file():
    raise SystemExit("Upstream Compose Theme.kt not found.")
theme = theme_file.read_text(encoding="utf-8")

theme, mode_count = re.subn(
    r'(decodeSettingsString\(AppConfig\.PREF_UI_MODE_NIGHT,\s*)"0"',
    r'\1"2"',
    theme,
)
if mode_count < 2:
    raise SystemExit("Could not set the LightX dark-theme default safely.")

theme, dynamic_count = re.subn(
    r'decodeSettingsBool\(AppConfig\.PREF_DYNAMIC_COLOR,\s*true\)',
    'decodeSettingsBool(AppConfig.PREF_DYNAMIC_COLOR, false)',
    theme,
)
if dynamic_count < 2:
    raise SystemExit("Could not disable dynamic colors safely.")

def recolor_block(source, start, end, mapping):
    a = source.index(start)
    b = source.index(end, a)
    block = source[a:b]
    for old, new in mapping.items():
        if old not in block:
            raise SystemExit(f"Expected theme color not found: {old}")
        block = block.replace(old, new, 1)
    return source[:a] + block + source[b:]

theme = recolor_block(
    theme,
    "private val LightColor = lightColorScheme(",
    "private val DarkColor = darkColorScheme(",
    {
        "Color(0xFF000000), // Black": "Color(0xFF168CC2), // LightX blue",
        "Color(0xFFE0E0E0), // Light Gray": "Color(0xFFD8EEFA), // LightX blue tint",
        "Color(0xFFf97910), // Orange": "Color(0xFFD6A84F), // LightX gold",
        "Color(0xFFFFE8D6), // Pale Orange": "Color(0xFFF8E8C4), // Pale gold",
        "Color(0xFF009966), // Green": "Color(0xFF177FA8), // Blue",
        "Color(0xFFA0F2D0), // Light Green": "Color(0xFFC5ECF8), // Light blue",
        "Color(0xFF00201A), // Dark Teal": "Color(0xFF002A3A), // Dark blue",
        "Color(0xFFE7E0EC), // Light Purple Gray": "Color(0xFFE0E9EF), // Cool gray",
        "Color(0xFF000000), // Black": "Color(0xFF005A7D), // Deep blue",
    },
)
theme = recolor_block(
    theme,
    "private val DarkColor = darkColorScheme(",
    "// Semantic Colors",
    {
        "Color(0xFFC0C0C0), // Silver Gray": "Color(0xFF35B6FF), // LightX blue",
        "Color(0xFF303030), // Dark Gray": "Color(0xFF002235), // Deep blue",
        "Color(0xFF474747), // Gray": "Color(0xFF004B6B), // Blue",
        "Color(0xFFE0E0E0), // Light Gray": "Color(0xFFBDEBFF), // Pale blue",
        "Color(0xFFf97910), // Orange": "Color(0xFFD6A84F), // LightX gold",
        "Color(0xFF4E2600), // Dark Brown": "Color(0xFF2A1B00), // Deep gold",
        "Color(0xFF6F3800), // Brown": "Color(0xFF4A350B), // Dark gold",
        "Color(0xFFFFE8D6), // Pale Orange": "Color(0xFFF8E3B0), // Pale gold",
        "Color(0xFF83D6B5), // Mint Green": "Color(0xFF79D6FF), // Cyan",
        "Color(0xFF00382E), // Dark Teal": "Color(0xFF003546), // Deep cyan",
        "Color(0xFF005143), // Teal": "Color(0xFF004D66), // Dark cyan",
        "Color(0xFFA0F2D0), // Light Green": "Color(0xFFC4EFFF), // Pale cyan",
        "Color(0xFF1C1B1F), // Near Black": "Color(0xFF080D16), // LightX black",
        "Color(0xFFE6E1E5), // Light Gray": "Color(0xFFE7F1FA), // LightX white",
        "Color(0xFF49454F), // Dark Gray": "Color(0xFF26364B), // Blue gray",
        "Color(0xFFCAC4D0), // Light Gray": "Color(0xFFB5C5D6), // Cool gray",
        "Color(0xFF938F99), // Grayish Purple": "Color(0xFF647B91), // Steel blue",
        "Color(0xFFC0C0C0), // Silver Gray": "Color(0xFF35B6FF), // LightX blue",
        "Color(0xFF0F0F12), // Near Black": "Color(0xFF080D16), // LightX black",
        "Color(0xFF1A191D), // Dark Gray": "Color(0xFF0C1420), // Dark navy",
        "Color(0xFF1E1D21), // Dark Gray": "Color(0xFF101A28), // Navy",
        "Color(0xFF282729), // Dark Gray": "Color(0xFF182538), // Blue slate",
        "Color(0xFF333234), // Dark Gray": "Color(0xFF213249), // Blue slate",
    },
)
theme = theme.replace(
    "val colorPingRed = Color(0xFFFF0099) // Pink Red",
    "val colorPingRed = Color(0xFFFF5B5B) // Red",
)
theme = theme.replace(
    "val colorConfigType = Color(0xFFf97910) // Orange",
    "val colorConfigType = Color(0xFFD6A84F) // LightX gold",
)
theme = theme.replace(
    "val colorFabActive = Color(0xFFf97910) // Orange",
    "val colorFabActive = Color(0xFF168CC2) // LightX blue",
)
theme_file.write_text(theme, encoding="utf-8")

# Use the LightX product name in the main profile screen title.
for file in strings_dir.glob("values*/strings.xml"):
    content = file.read_text(encoding="utf-8")
    content = re.sub(
        r'(<string\s+name="title_server"[^>]*>).*?(</string>)',
        r'\1LightX\2',
        content,
        count=1,
        flags=re.DOTALL,
    )
    file.write_text(content, encoding="utf-8")

print("Applied LightX dark navy, blue and gold Compose theme.")
if "LightX VPN" not in default_strings.read_text(encoding="utf-8"):
    raise SystemExit("App label branding was not applied.")
print("Applied LightX application ID, version, APK name and app label and theme.")
PY
