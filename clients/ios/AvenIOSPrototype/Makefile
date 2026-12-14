.PHONY: format format-check lint check test test-ui build-release

# Rewrite Swift files with swift-format (bundled with Xcode).
format:
	scripts/format.sh

# Report formatting differences without changing files.
format-check:
	scripts/format.sh --check

# SwiftLint, warnings fail.
lint:
	scripts/lint.sh --strict

# What CI should run.
check: format-check lint

# Unit tests on the newest iPhone simulator (set AVEN_DESTINATION to choose one).
test:
	scripts/test.sh unit

# UI tests, one per mock scenario.
test-ui:
	scripts/test.sh ui

# Release build: DEBUG-only previews must stay out of it.
build-release:
	scripts/test.sh release
