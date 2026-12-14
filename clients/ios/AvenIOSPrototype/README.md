# Aven iOS prototype

A self-contained SwiftUI prototype for monitoring Aven threads, responding to agent requests, and reviewing results on iPhone. The checkout includes the app, its runtime assets, previews, fixtures, and both test targets. It builds independently of the AvenMobile XcodeGen project in the sibling directory.

## Run on a simulator

Open `AvenIOS.xcodeproj` with Xcode and run the `AvenIOS` scheme on an iPhone simulator. Use iOS 17 or later. Xcode 27.2 was used for verification.

For an offline walkthrough, add `-mockScenario happy` in the scheme’s launch arguments. Other fixtures include `-mockScenario signedOut`, `-mockScenario githubOnly`, and `-mockScenario offline`. Without the mock argument the app uses the remote Aven service. Enter your server address and sign in by email to exercise the paths supported by both the app and server.

The mock flows include profile switching, Bot chat, native GitHub sign-in, notification preferences, and notification-tap routing. GitHub native authentication and APNs delivery need upstream server support. The legacy GitHub-only path directs the user to their server on the web.

## Verify

From this directory, run:

```sh
make check
make build-release
make test
make test-ui
```

Install SwiftLint for `make check`. The test script selects an available iPhone simulator. Set `AVEN_DESTINATION` to choose a device, or run `scripts/test.sh ci` to run unit and UI tests serially. `scripts/screenshots.sh <output-dir>` exports simulator screenshots from the mock flows. The original standalone CI recipe is preserved in `ci/standalone.yml` for reference.

## Provenance

Imported from the Aven iOS prototype snapshot `95449f63ba48c347c7c6e1c1f3d4be6034984828`. The app keeps its own Xcode targets and bundle identifier. Geist Mono is bundled with its [SIL Open Font License](AvenIOS/Resources/Fonts/Geist-OFL.txt). The remote client and transcript fixtures follow the [Aven native client contract](../../../docs/products/0004-native-client-contract.md).
