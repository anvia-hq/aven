#!/bin/sh
# Takes screenshots of every P0 screen against the mock server, at the default text size and at
# AX3, and saves them as PNGs.
#   scripts/screenshots.sh <output dir> [simulator udid]
# Without a udid it uses the same simulator as scripts/test.sh.
set -eu
cd "$(dirname "$0")/.."

out="${1:?usage: scripts/screenshots.sh <output dir> [simulator udid]}"
mkdir -p "$out"
if [ -n "${2:-}" ]; then
    destination="platform=iOS Simulator,id=$2"
else
    destination=$(scripts/test.sh destination)
fi

failed=0
for size in default ax3; do
    bundle="build/screenshots-$size.xcresult"
    rm -rf "$bundle"
    TEST_RUNNER_AVEN_SCREENSHOTS="$size" xcodebuild test -scheme AvenIOS -destination "$destination" \
        -only-testing:AvenIOSUITests/ScreenshotTests -resultBundlePath "$bundle" -quiet || failed=1
    tmp=$(mktemp -d)
    xcrun xcresulttool export attachments --path "$bundle" --output-path "$tmp"
    # The manifest maps each exported file to the attachment's name.
    /usr/bin/python3 - "$tmp" "$out" <<'PY'
import json, os, shutil, sys
src, out = sys.argv[1], sys.argv[2]
for test in json.load(open(os.path.join(src, "manifest.json"))):
    for item in test.get("attachments", []):
        name = item.get("suggestedHumanReadableName", "")
        base = name.split("_")[0] if name else ""
        if base.startswith(("default-", "ax3-")):
            shutil.copy(os.path.join(src, item["exportedFileName"]), os.path.join(out, base + ".png"))
            print(base)
PY
    rm -rf "$tmp"
done
if [ "$failed" -ne 0 ]; then
    echo "Some screens could not be reached; see the result bundles in build/." >&2
    exit 1
fi
