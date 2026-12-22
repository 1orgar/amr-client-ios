#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
cd "$SCRIPT_DIR"

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

ACTION="${1:-test}"
DEVICE_QUERY="${2:-${DEVICE_ID:-}}"

if [ "$ACTION" != "devices" ]; then
  echo "🔧 Generating AMRClient.xcodeproj via XcodeGen..."
  xcodegen generate
fi

resolve_default_sim_name() {
  python3 - <<'PY'
import json, subprocess
try:
    raw = subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"], text=True)
    data = json.loads(raw).get("devices", {})
    preferred = ["iPhone 18 Pro", "iPhone 17 Pro", "iPhone 16 Pro"]
    names = []
    for runtime, devs in sorted(data.items(), reverse=True):
        if "iOS" not in runtime:
            continue
        for d in devs:
            if d.get("isAvailable") and "iPhone" in d.get("name", ""):
                names.append(d["name"])
    for p in preferred:
        if p in names:
            print(p)
            raise SystemExit
    if names:
        print(names[0])
        raise SystemExit
except Exception:
    pass
print("iPhone 18 Pro")
PY
}

SIM_NAME="${SIM_NAME:-$(resolve_default_sim_name)}"
CONFIG="${CONFIGURATION:-Release}"
BUNDLE_ID="org.ksholokhov.amr.ios"

if [ -n "${SIM_OS:-}" ]; then
  SIM_DEST="platform=iOS Simulator,name=${SIM_NAME},OS=${SIM_OS}"
else
  SIM_DEST="platform=iOS Simulator,name=${SIM_NAME}"
fi

find_physical_devices() {
  local mode="$1"
  local query="${2:-}"
  python3 - "$mode" "$query" <<'PY'
import json, subprocess, sys, tempfile

mode = sys.argv[1]
query = (sys.argv[2] or "").strip().lower()

with tempfile.NamedTemporaryFile(suffix=".json") as f:
    subprocess.run(
        ["xcrun", "devicectl", "list", "devices", "--json-output", f.name],
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    with open(f.name, "r", encoding="utf-8") as jf:
        data = json.load(jf)

devices = []
for d in data.get("result", {}).get("devices", []):
    hp = d.get("hardwareProperties", {})
    cp = d.get("connectionProperties", {})
    dp = d.get("deviceProperties", {})
    if hp.get("reality") == "simulated":
        continue
    if hp.get("platform") != "iOS":
        continue
    devices.append({
        "name": dp.get("name") or "Unknown iOS Device",
        "udid": hp.get("udid") or d.get("identifier") or "",
        "identifier": d.get("identifier") or "",
        "os": dp.get("osVersionNumber") or "?",
        "state": cp.get("tunnelState") or "unknown",
        "transport": cp.get("transportType") or "-",
        "dev_mode": dp.get("developerModeStatus") or "unknown",
        "ddi": dp.get("ddiServicesAvailable"),
    })

if mode == "list":
    if not devices:
        print("No paired physical iPhone/iPad devices found.")
        sys.exit(0)
    for dev in devices:
        print(
            f"- {dev['name']} | iOS {dev['os']} | state={dev['state']} | "
            f"devMode={dev['dev_mode']} | transport={dev['transport']} | UDID={dev['udid']}"
        )
    sys.exit(0)

if query:
    matches = [
        d for d in devices
        if query in d["udid"].lower()
        or query in d["identifier"].lower()
        or query in d["name"].lower()
    ]
else:
    matches = [d for d in devices if d["state"] == "connected"]

if matches:
    d = matches[0]
    if d["state"] != "connected":
        sys.stderr.write(
            f"❌ Device '{d['name']}' ({d['udid']}) is currently unreachable (state={d['state']}).\n"
            "Connect your iPhone/iPad via USB or unlock it on the same Wi-Fi network as your Mac.\n"
        )
        sys.exit(2)
    if d["dev_mode"] == "disabled":
        sys.stderr.write(
            f"❌ Developer Mode is disabled on '{d['name']}' ({d['udid']}, iOS {d['os']}).\n"
            "On iPhone/iPad open: Settings → Privacy & Security → Developer Mode → On, "
            "restart the device, and confirm with your passcode.\n"
        )
        sys.exit(2)
    print(f"{d['identifier'] or d['udid']}\t{d['name']}\t{d['os']}")
    sys.exit(0)

sys.stderr.write("❌ No connected physical iPhone/iPad found.\n")
if devices:
    sys.stderr.write("Known paired devices:\n")
    for dev in devices:
        sys.stderr.write(f"  • {dev['name']} (iOS {dev['os']}, state={dev['state']}, UDID={dev['udid']})\n")
sys.stderr.write("Connect your iPhone/iPad via USB-C/Lightning, unlock the screen, and tap 'Trust This Computer'.\n")
sys.exit(2)
PY
}

build_for_device() {
  local dest="$1"
  echo "📱 Building AMRClientApp (${CONFIG}) for ${dest}..." >&2
  xcodebuild \
    -project AMRClient.xcodeproj \
    -scheme AMRClientApp \
    -configuration "$CONFIG" \
    -destination "$dest" \
    -allowProvisioningUpdates \
    build >&2 || return 1

  local settings target_dir wrapper
  settings="$(xcodebuild \
    -project AMRClient.xcodeproj \
    -scheme AMRClientApp \
    -configuration "$CONFIG" \
    -destination "$dest" \
    -showBuildSettings)"
  target_dir="$(printf '%s\n' "$settings" | awk -F ' = ' '$1 ~ /^[[:space:]]*TARGET_BUILD_DIR$/ {print $2; exit}')"
  wrapper="$(printf '%s\n' "$settings" | awk -F ' = ' '$1 ~ /^[[:space:]]*WRAPPER_NAME$/ {print $2; exit}')"
  printf '%s/%s\n' "$target_dir" "$wrapper"
}

case "$ACTION" in
  build)
    echo "🏗️ Building AMRClientApp for ${SIM_DEST}..."
    xcodebuild \
      -project AMRClient.xcodeproj \
      -scheme AMRClientApp \
      -destination "$SIM_DEST" \
      CODE_SIGNING_ALLOWED=NO \
      build
    ;;
  watch)
    WATCH_DEST="${WATCH_DEST:-generic/platform=watchOS Simulator}"
    echo "⌚ Building AMRWatchApp for ${WATCH_DEST}..."
    xcodebuild \
      -project AMRClient.xcodeproj \
      -scheme AMRWatchApp \
      -destination "$WATCH_DEST" \
      CODE_SIGNING_ALLOWED=NO \
      build
    ;;
  test)
    echo "🧪 Running AMRKitTests on ${SIM_DEST}..."
    xcodebuild \
      -project AMRClient.xcodeproj \
      -scheme AMRKitTests \
      -destination "$SIM_DEST" \
      CODE_SIGNING_ALLOWED=NO \
      test
    ;;
  all)
    echo "🏗️ Building AMRClientApp and running AMRKitTests on ${SIM_DEST}..."
    xcodebuild \
      -project AMRClient.xcodeproj \
      -scheme AMRClientApp \
      -destination "$SIM_DEST" \
      CODE_SIGNING_ALLOWED=NO \
      build
    xcodebuild \
      -project AMRClient.xcodeproj \
      -scheme AMRKitTests \
      -destination "$SIM_DEST" \
      CODE_SIGNING_ALLOWED=NO \
      test
    ;;
  devices)
    echo "📲 Paired physical iOS devices:"
    find_physical_devices list
    ;;
  device)
    APP_PATH="$(build_for_device "generic/platform=iOS")"
    echo "✅ Signed device build ready: ${APP_PATH}"
    ;;
  archive)
    ARCHIVE_PATH="${SCRIPT_DIR}/build/AMRClient.xcarchive"
    mkdir -p "${SCRIPT_DIR}/build"
    echo "📦 Archiving AMRClientApp (Release) to ${ARCHIVE_PATH}..."
    xcodebuild \
      -project AMRClient.xcodeproj \
      -scheme AMRClientApp \
      -configuration Release \
      -destination "generic/platform=iOS" \
      -archivePath "$ARCHIVE_PATH" \
      -allowProvisioningUpdates \
      archive
    echo "✅ Archive ready: ${ARCHIVE_PATH} (open in Xcode Organizer to Distribute to App Store Connect)"
    ;;
  install|deploy|run)
    DEVICE_LINE="$(find_physical_devices pick "$DEVICE_QUERY")"
    DEVICE_UDID="$(printf '%s' "$DEVICE_LINE" | cut -f1)"
    DEVICE_NAME="$(printf '%s' "$DEVICE_LINE" | cut -f2)"
    DEVICE_OS="$(printf '%s' "$DEVICE_LINE" | cut -f3)"
    echo "📲 Target device: ${DEVICE_NAME} (iOS ${DEVICE_OS}, ${DEVICE_UDID})"

    APP_PATH="$(build_for_device "generic/platform=iOS")"
    echo "📦 Installing ${APP_PATH} onto ${DEVICE_NAME}..."
    xcrun devicectl device install app --device "$DEVICE_UDID" "$APP_PATH"
    echo "✅ Installed ${BUNDLE_ID} onto ${DEVICE_NAME}."

    if [ "$ACTION" = "run" ]; then
      echo "🚀 Launching ${BUNDLE_ID} on ${DEVICE_NAME}..."
      xcrun devicectl device process launch --terminate-existing --device "$DEVICE_UDID" "$BUNDLE_ID"
    fi
    ;;
  *)
    echo "Usage: $0 [build|watch|test|all|devices|device|archive|install|run] [device-udid-or-name]"
    exit 1
    ;;
esac
