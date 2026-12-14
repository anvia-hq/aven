#!/bin/sh
# Builds and tests on an iOS simulator. Picks the newest available iPhone unless
# AVEN_DESTINATION is set (an xcodebuild -destination value).
#   scripts/test.sh           unit tests
#   scripts/test.sh ui        UI tests
#   scripts/test.sh ci        Unit and UI tests on one simulator, without clones
#   scripts/test.sh release   Release build (checks that DEBUG-only code stays out)
#   scripts/test.sh destination   Prints the simulator it would use
set -eu
cd "$(dirname "$0")/.."

kind="${1:-unit}"

if [ "$kind" = "release" ]; then
    exec xcodebuild build -scheme AvenIOS -configuration Release \
        -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO -quiet
fi

if [ -z "${AVEN_DESTINATION:-}" ]; then
    udid=$(xcrun simctl list devices available --json | /usr/bin/python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
ios = [(runtime, d) for runtime, ds in devices.items() if "iOS" in runtime for d in ds if d["name"].startswith("iPhone")]
if not ios:
    sys.exit("No iPhone simulator is available")
def version(runtime):
    # "...iOS-27-2" -> [27, 2]; stop at the first non-number ("...iOS-27-2-iPhone19-4").
    parts = []
    for part in runtime.rsplit("iOS-", 1)[-1].split("-"):
        if not part.isdigit():
            break
        parts.append(int(part))
    return parts
# Newest runtime first, then a plain "iPhone NN Pro" over other models (Air, e, foldables).
def rank(pair):
    name = pair[1]["name"]
    plain_pro = name.endswith(" Pro") and name.split()[1].isdigit()
    return (version(pair[0]), plain_pro, name)
runtime, device = max(ios, key=rank)
print(device["udid"])
')
    AVEN_DESTINATION="platform=iOS Simulator,id=$udid"
fi
if [ "$kind" = "destination" ]; then
    echo "$AVEN_DESTINATION"
    exit 0
fi
echo "Destination: $AVEN_DESTINATION"

set --
if [ "${GITHUB_ACTIONS:-}" != true ]; then
    set -- -quiet
fi

case "$kind" in
    unit) bundle=AvenIOSTests; set -- -only-testing:AvenIOSTests "$@" ;;
    ui) bundle=AvenIOSUITests; set -- -only-testing:AvenIOSUITests "$@" ;;
    ci)
        bundle=AvenIOSCI
        set -- -parallel-testing-enabled NO -only-testing:AvenIOSTests -only-testing:AvenIOSUITests \
            -test-timeouts-enabled YES -default-test-execution-time-allowance 300 \
            -maximum-test-execution-time-allowance 300 "$@"
        ;;
    *) echo "Unknown kind: $kind (unit, ui, ci, release or destination)" >&2; exit 2 ;;
esac

exec xcodebuild test -scheme AvenIOS -destination "$AVEN_DESTINATION" \
    -resultBundlePath "build/$bundle.xcresult" "$@"
