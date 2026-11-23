# Tempo v0.8.2

Tempo is a native macOS SwiftUI app for planning your schedule, timing Focus sessions, and reviewing how you spend your time.

- **Today** shows the live schedule and Focus timer.
- **Calendar** lets you schedule blocks and optionally import selected events from Apple Calendar.
- **Todo** connects priorities and planned durations to scheduled blocks.
- **Time** compares planned, scheduled, and actual time across dates and categories.

## Build and test

Tempo targets macOS 14 or later. Install Apple's command-line developer tools and Python 3, then run:

```sh
./build.sh --test
```

This builds the standalone app and runs the state test suite. To try the app, open `build.noindex/Tempo.app`.

Use the shared **Tempo** scheme in `Tempo.xcodeproj` to build the app and WidgetKit extension with Xcode. Live desktop widgets require the host and extension to be signed with access to the same App Group. `Scripts/build-widgets.sh --release` takes signing settings from your local environment. The production widgets show NOW, TODO, and TIME. Todo editing and Focus controls open Tempo.

## Data and source

Tempo stores its records locally in `~/Library/Application Support/Tempo`. Use the File menu to export or restore a backup. Apple Calendar import reads the calendars and date range you select.

- `Sources/` contains SwiftUI screens, shared models, and persistence.
- `Widgets/` contains WidgetKit timelines and views.
- `Tests/` contains state and integration tests with synthetic data.
- `Resources/AppIcon.icns` is the Flow T app icon.
