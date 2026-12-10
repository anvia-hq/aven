#!/bin/sh
# Formats every Swift file in place with the swift-format bundled in Xcode.
# Use `scripts/format.sh --check` to only report files that need formatting.
set -eu
cd "$(dirname "$0")/.."
paths="AvenIOS AvenIOSTests AvenIOSUITests"

swift_format() {
    if [ "$(uname -s)" = Darwin ]; then
        exec xcrun swift-format "$@"
    fi
    exec swift-format "$@"
}

if [ "${1:-}" = "--check" ]; then
    swift_format lint --strict --recursive --parallel $paths
fi
swift_format format --in-place --recursive --parallel $paths
