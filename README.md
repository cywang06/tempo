# Tempo

Tempo is a native macOS app for planning your day, making room for focus, and seeing where your time went. This repository is an MIT-licensed showcase and source release.

- **Today** brings your schedule and the in-app Focus timer together.
- **Calendar** shows day, week, and month views and can import selected Apple Calendar events as local copies.
- **Todo** connects priorities to time. Place tasks in the **Priority Landscape**, estimate effort, and schedule work.
- **Time** compares **Planned** Todo effort, **Scheduled** timed blocks, and **Actual** saved active time. Pauses stay out of Actual.
- **Tempo Hub** brings NOW, TODO, and TIME to the macOS desktop.

## Screenshots

![Tempo Today with a synthetic schedule and an idle Focus timer](docs/images/today-synthetic.png)

*Today in a development build with a synthetic schedule.* [See Time on an isolated, empty first launch](docs/images/first-launch-time.png).

## Build and run from source

The app and widget extension target **macOS 14.0 or later**. The development Mac ran **macOS 26.6.2 with Xcode 27.2 (27B52)**. [CI](https://github.com/cywang06/tempo/actions/workflows/ci.yml) builds with **Xcode 26.4.1 on macOS 26**. The Xcode project supports Apple silicon and Intel.

1. Clone the repo and open `Tempo.xcodeproj` in one of those Xcode versions.
2. Select the shared **Tempo** scheme and **My Mac**, then choose **Product → Run**. The default project builds the app with a local ad hoc signature.
3. To build and exercise the widgets, configure your own **Apple Development** identity in Xcode. Use the same signing team and team-prefixed App Group for the app and its embedded extension. [Apple's App Group documentation](https://developer.apple.com/documentation/xcode/accessing-app-group-containers)

The widget build script applies matching entitlements to both targets. With Python 3 and Xcode available, supply your team's ID and the local signing identity shown by `security find-identity -v -p codesigning`:

```sh
export TEMPO_WIDGET_TEAM="<your-team-id>"
export TEMPO_WIDGET_SIGN_IDENTITY="<your-local-signing-identity>"
./Scripts/build-widgets.sh --release
```

Extract the ZIP produced locally under `outputs/` and open its `Tempo.app` in Finder to publish the first widget snapshot. For the standalone build and automated tests, run `./build.sh --test`.

## Set up Tempo Hub

Right-click the desktop and choose **Edit Widgets → Tempo → Tempo Hub**. Medium and Large sizes are available. Each copy shows its initial view on placement. To switch tabs independently, assign a different **Widget slot** to each copy in **Edit Widget**. Inline Todo completion and reopening require **macOS 26.0 or later** and a working App Group.

## Known limitations

- The project publishes source code. A signed installer or app binary is unavailable on GitHub.
- Inline widget Focus controls are disabled. Use **Open Focus Timer** in the TIME view to control the session in Tempo.
- Desktop widget behavior was verified only on the developer's Mac. Cross-Mac signing, App Group access, and widget behavior remain unverified. macOS controls widget refresh timing.

## Privacy and local data

Tempo saves records in `~/Library/Application Support/Tempo`. The signed widget reads a limited snapshot in the App Group shared by the app and extension. Apple Calendar import requests permission and copies only the events you select into Tempo. Use the **Backup** menu to export or restore your records. [Data and privacy](docs/PRIVACY.md)

## License and support

Tempo is released under the [MIT License](LICENSE), copyright © 2026 cywang06. See the [changelog](CHANGELOG.md) for source release history. Report bugs in [GitHub Issues](https://github.com/cywang06/tempo/issues) with your macOS and Xcode versions and synthetic examples.
