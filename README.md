# Tempo

Tempo is a native macOS app for planning your day, making room for focus, and seeing where your time went.

- **Today** brings your schedule and Focus timer together. Pause and resume a session or run a standalone timer.
- **Calendar** shows your schedule in day, week, and month views. Bring selected Apple Calendar events in as local copies.
- **Todo** connects priorities to time. Arrange tasks in the **Priority Landscape**, estimate effort, and schedule work.
- **Time** compares **Planned** effort, **Scheduled** timed blocks, and **Actual** saved active time. All-day events contribute no scheduled duration. Paused time stays out of Actual.
- **Tempo Hub** shows NOW, TODO, and TIME on the desktop. An unassigned Hub shows its initial view and explains how to choose a slot.

![Tempo Time view on an isolated first launch, with no recorded or scheduled time](docs/images/first-launch-time.png)

## Availability

**v0.8.3-beta.1 is a source preview.** A downloadable installer requires Developer ID signing, notarization, and a clean installation check. Follow [GitHub Releases](https://github.com/cywang06/tempo/releases) for availability and see the [release notes](RELEASE_NOTES.md).

## Build and first launch

The app targets macOS 14.0 and builds for Apple silicon and Intel. The release uses a recent Xcode that supports the macOS 26 SDK. Install Xcode and Python 3, then run:

```sh
./build.sh --test
open build.noindex/Tempo.app
```

This builds the standalone app for your Mac. To build the host and its WidgetKit extension, open `Tempo.xcodeproj`, choose **Tempo → My Mac**, and configure signing as described in the [release guide](docs/RELEASE.md). On first launch, create a Todo, open Calendar to schedule a block, or start a standalone Focus session in Today.

## Set up Tempo Hub

After launching a signed host with a matching App Group, right-click the desktop and use **Edit Widgets → Tempo → Tempo Hub**. Medium and Large are available. Choose a different **Widget slot** in **Edit Widget** for each copy to switch tabs independently. On macOS 26 or later, a compatible signed build supports inline Todo completion and reopening. **TIME opens the Focus timer in Tempo.** Widget refresh timing is controlled by macOS. App Group behavior on a separately signed external installation still needs validation.

## Your data

Tempo keeps records locally in Application Support. Backup and restore are available from the **Backup** menu. Apple Calendar import requests permission and copies selected events into Tempo. See [Data and privacy](docs/PRIVACY.md) for the storage and backup details.

See the [changelog](CHANGELOG.md) for release history. For bugs, use [GitHub Issues](https://github.com/cywang06/tempo/issues) and include your macOS version, Tempo build, and the steps to reproduce. Use synthetic examples for logs or screenshots.
