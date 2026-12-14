#!/bin/sh
# Lints with SwiftLint (`brew install swiftlint`). Extra arguments go to swiftlint,
# e.g. `scripts/lint.sh --strict` as CI does, or `scripts/lint.sh --fix`.
set -eu
cd "$(dirname "$0")/.."
if ! command -v swiftlint >/dev/null 2>&1; then
    echo "swiftlint is not installed: brew install swiftlint" >&2
    exit 1
fi
exec swiftlint lint --quiet "$@"
