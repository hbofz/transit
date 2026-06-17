#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "Usage: $0 <chrome-extension-id>" >&2
  exit 64
fi

EXTENSION_ID="$1"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT/build/TransitDrop.app"
HOST_BIN="$APP_DIR/Contents/MacOS/TransitDropHost"
HOST_NAME="com.hamzah.transitdrop"
HOST_DIR="$HOME/Library/Application Support/Google/Chrome/NativeMessagingHosts"
HOST_MANIFEST="$HOST_DIR/$HOST_NAME.json"

if [[ ! -x "$HOST_BIN" ]]; then
  echo "Missing host binary: $HOST_BIN" >&2
  echo "Run ./scripts/build.sh first." >&2
  exit 66
fi

mkdir -p "$HOST_DIR"

/usr/bin/python3 - "$HOST_MANIFEST" "$HOST_BIN" "$EXTENSION_ID" <<'PY'
import json
import sys

manifest_path, host_bin, extension_id = sys.argv[1:4]
payload = {
    "name": "com.hamzah.transitdrop",
    "description": "TransitDrop download capture host",
    "path": host_bin,
    "type": "stdio",
    "allowed_origins": [f"chrome-extension://{extension_id}/"],
}
with open(manifest_path, "w", encoding="utf-8") as f:
    json.dump(payload, f, indent=2)
    f.write("\n")
PY

echo "Registered $HOST_NAME for chrome-extension://$EXTENSION_ID/"
echo "$HOST_MANIFEST"

