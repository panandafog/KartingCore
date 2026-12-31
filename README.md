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

`PilotIdentity` combines archive and Activity Box favorites within a club. `PilotLink` rejects conflicting IDs. `PilotResultIndex` checks the kart, lap, name, and start time, and `PilotRaceMatch` compares protocols when the start times differ. `LiveBoardLinks` checks the participants on two timing boards before linking a driver to a public profile. `PilotLookup` orders related personal races, six preceding 15-minute slots and shared archive visits. Both clients use `next` to decide whether to fetch another protocol, query a ranking window or stop. Only an unambiguous archive row with a matching lap, kart, historical alias and time window can confirm a historical link.

Each app owns its HTTP and WebSocket connections, credential storage, and UI.

`PrimoCabinet` defines the Apex Timing member routes and parses sign-in responses, available filters, and ranked pages. A profile link requires a matching member ID and center in the published link. The mobile parsers keep each track and kart category separate, preserve missing sectors, and build lap requests from the published roster. The clients handle passwords, HTTP cookies and session renewal.

`PrimoLiveDetailsRequest` builds the two Apex queries for a selected timing row. `PrimoLiveDriverDetails` reads the lap window, sector splits, pit stops and published member ID. A client must discard responses after a heat change because the server can reuse row IDs. `PrimoLiveCandidate` selects a unique timing row by nickname and confirms participation only when the published member ID matches the signed-in account.

`PrimoArchiveIdentity` finds candidate sessions using the account nickname, best lap and approximate start. It checks the owner's finish against the signed-in classification before linking the drivers. A Best Times search alone cannot confirm a profile.

The public Primo archive can omit driver names. `PrimoArchiveParser` keeps results with a positive kart number and exposes a missing name as `DriverResult.publishedName == nil` (`name` stays an empty string). Clients should display a localized kart label. Anonymous laps belong to one kart in one heat. Duplicate karts, a named occupant, a lap counter reset or conflicting times invalidate that kart's anonymous replay. Official standings and kart rankings remain available. Anonymous entries are excluded from pilot matching.

## Race analytics

- `RacePace` compares drivers by the median of at least two eligible laps. It also reports the mean of the three fastest laps and how many laps finished within 500 ms of the best.
- `PersonalRaceStats` and `LapSummary` use positive positions and times. Progress periods follow the Moscow calendar.
- `KartPaceAdjustment` compares the same driver across karts on the same day, layout and source. Each connected group has its own median baseline. Negative percentages indicate a faster pace within that group. Karts without shared evidence remain unranked.

### Driver-adjusted kart rankings

`KartPaceAdjustment.scores(samples:)` retains the classic fit for valid inputs. Pass `method: .balanced` to downweight log gaps above 0.04 and shrink sparse estimates toward the fleet mean with a ridge penalty of 1.5. The `.recent` variant also halves a comparison’s weight every two Moscow days relative to the newest comparison in its connected group. Both new methods discard ambiguous heats where one driver appears on multiple karts. Neither filters other heats from that visit.

`drivers` counts distinct provider-scoped identities. `comparisons` counts driver/day/source/layout contexts for the kart. These are sample sizes, not confidence levels. Timing alone cannot distinguish vehicle performance from traffic, changing layouts, weight, or a driver's learning curve.

### Direct kart comparisons

Use `KartPaceAdjustment.headToHead(samples:)` on the same single-club input. Each kart lists only opponents driven by at least one common driver on the same Moscow day, layout and source. Ambiguous multi-kart heats are excluded. Results are ordered by distinct driver count and then kart number. This comparison is descriptive and independent of the selected ranking method.

Within each context, take the best lap per heat and then the median per kart. Subtract the opponent's time from the selected kart's time. Take the median gap per driver across contexts and finally the median across drivers. Negative values favor the selected kart. Each driver casts one vote, with gaps rounded to the nearest millisecond. The earlier and later splits repeat this procedure for visits where all heats on one kart precede all heats on the other. A driver may contribute to both splits on different days. Interleaved or simultaneous runs contribute only to the overall comparison. Driver IDs never appear in the output.

### Experimental kart trends

Call `KartPaceAdjustment.trends(samples:period:now:)` only when the user enables this experiment. It does not change any ranking. A week compares two consecutive three-day windows and a fortnight compares two six-day windows, ending at today's Moscow midnight. This excludes today and any partial day at the start. A one-day period yields no estimates.

Peers share at least three eligible heats on at least two days and at least 20% of the smaller history. This describes co-participation only. It cannot establish an official class or model. Only identifiable driver samples are used.

For each peer, compare same-driver daily log time ratios in the same source, known layout and driving order. Exclude ambiguous multi-kart heats, overlapping stints and absolute log gaps above 0.08. Each window uses the median per driver and then across drivers. The change is the median across matched strata per peer, then across peers, converted back to a relative percentage. It requires three peers, five drivers and two days per window. Drivers may differ between windows. Negative means faster relative to those peers. Agreement counts peers with the same direction. This is descriptive and cannot identify maintenance or predict future pace.

### Experimental kart swaps and rotations

For an opt-in kart detail screen, call `KartPaceAdjustment.insights(samples:)` once for the club and selected period. It returns sections by kart, source and layout, with the largest driver sample first. A section needs a three-driver time, at least two active days or an exchange. `benchmark.dailyBests` is chronological and uses Moscow day starts. Swaps and rotations are newest first. For either kart, both driver gaps use that kart's time minus its opponent's time. The first gap belongs to the driver who used the selected kart first. A zero is a tie. No identifiers of individual drivers are returned.

Call `KartPaceAdjustment.crossovers(samples:)` only for an opt-in historical analysis. Supply all available results for one club. It groups by source and Moscow day and checks the layout, start time and assignments within each heat. Missing layouts only match other missing layouts. Duplicate laps for one assignment use its best time. A driver on multiple karts, a kart with multiple drivers, or conflicting timestamps invalidate the heat. Anonymous or absent results in the upstream collection can limit what the analysis detects.

- A complete rotation requires N consecutive observed heats with the same N drivers and N karts (N ≥ 3). Every driver must use every kart exactly once. Starts must be at most 45 minutes apart. The search advances one heat after a failed candidate, so a preceding qualifying heat does not mask a complete series.
- In this balanced design, the mean time on a kart minus the overall mean separates additive driver and heat effects. Negative values mean faster. Rank and gap ranges include the full result, ties, and refits removing one driver or one heat at a time. These ranges describe sensitivity. They do not estimate probabilities. Held-out checks compare the remaining drivers’ estimates with the omitted driver's actual times within the series. Comparisons within a series are dependent.
- A swap requires two drivers exchanging the same two karts within 45 minutes. The gap averages the two within-driver time differences in the same direction. This cancels a change common to both drivers. Traffic and individual improvement can still affect the result. The earliest completed exchange uses the closest available first heat. A result can contribute to one swap or one rotation.

The calculation returns aggregate results without driver IDs. It does not alter any ranking.

### Experimental reference times

Use `KartPaceAdjustment.benchmarks(samples:)` for an optional historical view. For each kart, source and trimmed layout, it reports the fastest observed time and the thresholds reached by at least two or three distinct drivers. Repeated laps by the same driver count once, even across days. The median daily best needs at least three active Moscow days and gives each day equal weight. Missing evidence yields `nil`. Ambiguous assignments do not contribute. A heat with conflicting layouts is skipped.

A large gap can reflect different conditions or an unusual lap. Preserve the observed record and avoid describing these reference times as corrected records, personal targets or predictions. Sample sizes refer only to identifiable drivers in the supplied results.

### Offline evaluation

Run `swift run -c release --package-path Tools KartPaceCheck /path/to/data 2026-12-21 2026-12-26 --stability`. The tool is separate from the library and makes no network requests. Supply one file per club (`drive.txt`, `premium.txt`, `narvskaya.txt`, `revo.txt`, `pulkovo.txt`). Use empty files for missing clubs. Each line contains five space-separated integers, e.g. `7 3 12 1797883200 32765` for kart, local driver index (0 if unknown), local heat index, Unix seconds and best lap in ms. Use a single source and layout per file, with consistent local indices. Keep real inputs outside Git.

Each test day uses only the preceding seven Moscow days. For each driver, compare the median of their best laps per heat on each kart. Exclude ambiguous multi-kart heats and exact ties. All methods use the same pairs with a shared group in every fit. Each possible pair gets 1/N of that driver's day, where N includes pairs without predictions. A predicted tie earns half a point. The error column is 100 times mean absolute error in log time ratios. The equal baseline always predicts zero difference. The optional stability check removes each contributing driver or heat from the final training window in turn and reports the share of the three leading karts retained in the largest group. Display percentages are rounded to tenths, so tied ranks use kart ID order.

Optional diagnostics can be combined.

- `--trends` prints experimental coverage and shifts for both periods ending on the last specified day.
- `--crossovers` looks for exchanges and complete rotations within the selected dates. It skips days containing anonymous rows and prints how many days it skipped.
- `--sensitivity` refits each seven-day training window after removing each contributing driver and each Moscow day in turn. A stable pair keeps its strict order in every refit. A tie, missing kart or split group fails this check. The summary compares the balanced ranking on stable and remaining held-out pairs. This computation is offline only.
- `--benchmarks` compares three historical reference times with the next day's best observed lap on the same kart. Each kart-day has equal weight. Median absolute errors use only cases with all three estimates. The denominator includes every kart-day with at least one previous observation in the training window.

The direct checks compare the historical median gap and the balanced prediction on the same subset of held-out pairs. Order reversal means the historical median gap has opposite signs in the two order splits. These subsets overlap. The earlier and later groups can differ in driver skill or conditions, so a reversal does not establish a causal effect.

## Use the package with an app

Each client chooses a published release independently. SwiftPM resolves the exact version from GitHub and records its commit in the client's `Package.resolved`. A separate checkout of this repository is only needed to work on the package.

| Client | Version selection | Integration |
| --- | --- | --- |
| [iOS](https://github.com/panandafog/KartingSPb) | `project.yml` and the generated Xcode project | Xcode links KartingCore. For 0.14.0 the app copies the venue configuration at update time and verifies it in CI. |
| [Android](https://github.com/panandafog/KartingSPb-Android) | `core/Package.swift` | Host tests use SwiftPM. Gradle builds the ARM64 JNI library and packages venue data from the same resolved checkout. |

The 0.14.0 and earlier versions are available as [Git tags](https://github.com/panandafog/KartingCore/tags). On the development branch, SwiftPM also bundles the configuration for clients that call `ActivityBoxVenue.bundled(for:)`.

## Releases

Use stable semantic versions without a leading `v`. Use a patch for fixes, a minor version for new functionality and a major version for breaking changes. During 0.x development, use a minor version for breaking changes and document the migration. Never move a published tag.

1. Merge the package change into `main` with offline tests. Run `swift test` locally.
2. Open [Release KartingCore](https://github.com/panandafog/KartingCore/actions/workflows/release.yml) on `main`. Enter a new `X.Y.Z` and release notes covering compatibility and any migration steps.
3. The workflow checks the version, runs the test suite, builds in release mode and creates a [GitHub Release](https://github.com/panandafog/KartingCore/releases) at the tested commit. A newer commit on `main` requires a fresh run.
4. Update each client separately when ready. Follow its README to change the exact version, regenerate the lockfile, inspect the resolved commit and run the integration checks before merging. Publishing a package does not update or release either app.

See [AGENTS.md](AGENTS.md) for provider conventions and verification commands.
