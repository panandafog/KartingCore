# KartingCore

Shared Swift models, calculations and timing parsers for Karting SPb. The package uses Foundation and has no network or device dependencies.

Keep this directory next to the iOS and Android project directories. Both apps expect `../KartingCore` relative to their project root.

- `Sources/KartingCore/Domain` defines tracks, provider identities, account profiles, results, pilot and kart profiles, rankings, lap trends and pilot matching. `PilotRaceMatch` compares protocols within one club. `LiveBoardLinks` verifies the two live rosters before linking a participant to a public profile.
- `Sources/KartingCore/Providers` decodes Kart Chrono, public archive and Activity Box responses. Each socket owns its previous snapshot or delta state. Pass the original URL or a track-scoped reference to preserve source identity.
- `Providers/ActivityBox` prepares validated request descriptions, parses login and device responses, and handles license and sign-in QR formats. Each app owns its HTTP transport, encrypted storage and renewal scheduling. Never log a request, QR payload or session.
- `Resources/ActivityBoxVenues.json` is bundled by XcodeGen and Gradle directly. The package itself performs no file I/O.
- `Tests/KartingCoreTests` contains offline fixtures. Run `swift test` from this directory.

Xcode and the Android host tests use the Swift package directly. The Android ARM64 build compiles the package sources as a separate Swift module, then links it into the JNI library. Keep JNI types, transport, credentials, screens and device services in the platform projects.
