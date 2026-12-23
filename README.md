# KartingCore

KartingCore is the Swift package behind Karting SPb. It turns timing feeds and race archives into race results, lap histories, and driver profiles. Both apps use the same rules for matching pilots and calculating lap statistics.

[Karting SPb for iOS](https://github.com/panandafog/KartingSPb) · [Karting SPb for Android](https://github.com/panandafog/KartingSPb-Android) · [Project issues](https://github.com/panandafog/KartingSPb/issues)

## Run the package tests

The package uses Swift 6 and Foundation. Its tests use local fixtures and run independently of either app. On macOS, use macOS 14 or later.

```sh
swift test
```

[GitHub Actions](.github/workflows/tests.yml) runs the same offline tests on a hosted macOS runner for pushes to `main` and `feature/**`, and for pull requests into `main`. The client repositories check integration with Xcode and the Android JNI bridge separately.

## Where the code lives

| Path | Responsibility |
| --- | --- |
| [Domain](Sources/KartingCore/Domain) | Tracks, venue links, directions, regular hours, identities, account profiles, race results, rankings, lap trends, pilot matching, personal race detection, lap estimates, and voice announcement triggers |
| [Providers](Sources/KartingCore/Providers) | Kart Chrono and public archive parsing, live timing updates, and provider-specific formats |
| [ActivityBox](Sources/KartingCore/Providers/ActivityBox) | Validated request descriptions, sign-in and license QR formats, session responses, profile and photo updates, memberships, inbox messages, dashboard opening hours, race protocols, and live snapshots |
| [Primo](Sources/KartingCore/Providers/Primo) | Kart-Center history, replay laps and sectors, kart rankings, public record groups, Apex Timing socket and polling updates, live driver details, member profiles, Best Times filters, personal race history and mobile lap data |
| [Resources](Resources) | Club configuration bundled by the iOS and Android builds |
| [Tests](Tests/KartingCoreTests) | Offline examples and regression tests |

`PilotIdentity` combines archive and Activity Box favorites within a club. `PilotLink` rejects conflicting IDs. `PilotResultIndex` checks the kart, lap, name, and start time, and `PilotRaceMatch` compares protocols when the start times differ. `LiveBoardLinks` checks the participants on two timing boards before linking a driver to a public profile. Each app owns its HTTP and WebSocket connections, credential storage, and UI.

`PrimoCabinet` defines the Apex Timing member routes and parses sign-in responses, available filters, and ranked pages. A profile link requires a matching member ID and center in the published link. The mobile parsers keep each track and kart category separate, preserve missing sectors, and build lap requests from the published roster. The clients handle passwords, HTTP cookies and session renewal.

`PrimoLiveDetailsRequest` builds the two Apex queries for a selected timing row. `PrimoLiveDriverDetails` reads the lap window, sector splits, pit stops and published member ID. A client must discard responses after a heat change because the server can reuse row IDs. `PrimoLiveCandidate` selects a unique timing row by nickname and confirms participation only when the published member ID matches the signed-in account.

`PrimoArchiveIdentity` finds candidate sessions using the account nickname, best lap and approximate start. It checks the owner's finish against the signed-in classification before linking the drivers. A Best Times search alone cannot confirm a profile.

## Race analytics

- `RacePace` compares drivers by the median of at least two eligible laps. It also reports the mean of the three fastest laps and how many laps finished within 500 ms of the best.
- `PersonalRaceStats` and `LapSummary` use positive positions and times. Progress periods follow the Moscow calendar.
- `KartPaceAdjustment` compares the same driver across karts on the same day, layout and source. Each connected group has its own median baseline. Negative percentages indicate a faster pace within that group. Karts without shared evidence remain unranked.

## Use the package with an app

Each client expects a checkout named `KartingCore` next to its project directory. You only need the client you are working on. A full workspace looks like this.

```text
workspace/
├── KartingCore/
├── KartingSPb/
└── KartingSPb-Android/
```

| Client | How it consumes KartingCore |
| --- | --- |
| [iOS](https://github.com/panandafog/KartingSPb) | Xcode loads the local Swift package. The iOS test workflow fetches a specific core commit. |
| [Android](https://github.com/panandafog/KartingSPb-Android) | Host tests use SwiftPM. The APK build compiles the same Swift sources for ARM64 and links them into the Android JNI library. |

Both builds bundle [ActivityBoxVenues.json](Resources/ActivityBoxVenues.json) directly. Check the client README for the compatible package tag and toolchain. A local edit in this checkout affects every client that points to it.

## Changing a shared API

1. Start a branch from `main`. If you used the app README’s shallow clone command, you may only have a release tag. With a clean working tree, fetch `main` and branch from the fetched commit.

   ```sh
   git fetch origin main
   git switch -c feature/my-change FETCH_HEAD
   ```

2. Add a fixture for the behavior and run `swift test`.
3. Build the affected clients against the same checkout. Check the Android bridge when changing a model, identifier, or response format.
4. Link changes across repositories. Once a compatible core revision is published, update the clients that depend on it, including the iOS CI pin and setup instructions.

See [AGENTS.md](AGENTS.md) for provider-specific conventions and client verification commands.
