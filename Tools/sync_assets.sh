#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
ROOT_DIR="$( cd "$SCRIPT_DIR/.." && pwd )"
SRC_ASSETS="${1:-$ROOT_DIR/../amr/SharedAssets/Assets.xcassets}"
DST_ASSETS="$ROOT_DIR/Resources/Assets.xcassets"

if [ ! -d "$SRC_ASSETS" ]; then
    echo "❌ SharedAssets not found at: $SRC_ASSETS"
    exit 1
fi

echo "🎨 Syncing Assets.xcassets from $SRC_ASSETS -> $DST_ASSETS..."
rm -rf "$DST_ASSETS"
mkdir -p "$DST_ASSETS"
cp -R "$SRC_ASSETS/"* "$DST_ASSETS/"

# Remove macOS-only and obsolete pre-iOS-10 @1x icon PNGs, and keep clean iphone/ipad/ios-marketing entries
APPICON_DIR="$DST_ASSETS/AppIcon.appiconset"
if [ -d "$APPICON_DIR" ]; then
    rm -f "$APPICON_DIR"/mac_icon_*.png \
          "$APPICON_DIR"/icon_20pt@1x.png \
          "$APPICON_DIR"/icon_29pt@1x.png \
          "$APPICON_DIR"/icon_40pt@1x.png \
          "$APPICON_DIR"/icon_76pt@1x.png
    python3 - "$APPICON_DIR/Contents.json" << 'PYEOF'
import json
import sys

path = sys.argv[1]
with open(path, "r", encoding="utf-8") as f:
    data = json.load(f)

images = []
for img in data.get("images", []):
    idiom = img.get("idiom")
    if idiom == "mac":
        continue
    if idiom == "universal" and img.get("platform") == "ios":
        continue
    if idiom in ("iphone", "ipad") and img.get("scale") == "1x":
        continue
    images.append(img)
data["images"] = images

with open(path, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
PYEOF

    # Also create AMRBrandIcon.imageset so SwiftUI Image("AMRBrandIcon") renders crisply in Welcome/About views
    BRAND_ICON_DIR="$DST_ASSETS/AMRBrandIcon.imageset"
    mkdir -p "$BRAND_ICON_DIR"
    cp "$APPICON_DIR/icon_1024pt@1x.png" "$BRAND_ICON_DIR/AMRBrandIcon.png"
    cat << 'JSONEOF' > "$BRAND_ICON_DIR/Contents.json"
{
  "images" : [
    {
      "filename" : "AMRBrandIcon.png",
      "idiom" : "universal"
    }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
JSONEOF
fi

find "$DST_ASSETS" -name ".DS_Store" -delete 2>/dev/null || true
echo "✅ Assets.xcassets synced cleanly for iOS/iPadOS."
