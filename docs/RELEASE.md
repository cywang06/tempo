# Building and distributing Tempo

## Local builds

- `./build.sh --test` builds the standalone app and tests.
- The shared **Tempo** Xcode scheme builds the host and WidgetKit extension.
- `Scripts/build-widgets.sh --release` makes a local signed package when an authorized local signing identity and matching team are configured. A development-signed package is for local validation.
- Widget sharing requires matching host and extension App Group entitlements. Inline Todo needs macOS 26 or later. Use the in-app Focus timer.

GitHub CI uses macOS 26 with Xcode 26.4.1. It runs the state suite and compiles the universal host and embedded extension with the release action setting.

## Distribution pipeline (dormant)

Tempo is published as a showcase and source release. The project keeps its draft packaging workflow for reference.

A public download requires an authorized Developer ID Application certificate, an Apple notary submission, a stapled ticket, and successful Gatekeeper and clean-install verification. App Groups configured as team-prefixed identifiers must match the signing team. Validate the host and extension on a fresh Mac before publishing a draft.

The manual distribution workflow requires a protected `macos-distribution` environment. Set these values only after the authorized credentials exist:

| Type | Name |
| --- | --- |
| Environment variable | `APPLE_TEAM_ID` |
| Environment secret | `DEVELOPER_ID_P12_BASE64` |
| Environment secret | `DEVELOPER_ID_P12_PASSWORD` |
| Environment secret | `NOTARY_APPLE_ID` |
| Environment secret | `NOTARY_APP_PASSWORD` |

Dispatch the workflow on `main` for an existing version tag and matching draft release. The packaging helper comes from the authorized main branch and builds the exact tagged application source. It validates the version, builds, signs, notarizes, staples, checks the staged package, and uploads to the draft. Before publishing, verify the download and SHA-256 from an independent Mac, including startup, existing data, widgets, App Group sharing, and permissions. Retain the previous app and a data backup for rollback.

The source is available under the [MIT License](../LICENSE).
