# Contributing to KartingCore

KartingCore is a standalone Swift package shared by [KartingSPb for iOS](https://github.com/panandafog/KartingSPb) and [KartingSPb for Android](https://github.com/panandafog/KartingSPb-Android). See the [client integration notes](README.md#use-the-package-with-an-app).

## Workflow

- Base package work on `main` and target `main` in package pull requests. A checkout cloned from a tag may have a detached HEAD. Inspect `git status -sb` before editing or changing revisions.
- Keep shared implementation and tests here. Read the other repository's `AGENTS.md` before changing a client. Commit each repository separately and link related pull requests.
- Search [project issues](https://github.com/panandafog/KartingSPb/issues) before opening a new one. Write issues in English and name the affected clients. Use synthetic examples.

## Design

- Keep shared types and calculations in `Sources/KartingCore/Domain`. Keep external formats, validated request construction, and response parsing in `Sources/KartingCore/Providers`.
- Use Foundation APIs available on both Apple and Android builds. Keep platform UI, network execution, secure storage, and JNI marshalling in the clients. The Android device build compiles the source directory directly, so changes to SwiftPM dependencies or resources also need an Android build plan.
- SwiftPM bundles `Resources/ActivityBoxVenues.json` for iOS. Android packages the file from its resolved checkout. Keep one source of club configuration. Never include a user's code, token, QR payload, or profile in a fixture, log, or issue.
- Scope identifiers to the provider and track. Reject ambiguous pilot matches. Equal names alone cannot confirm identity. Keep large provider IDs lossless and preserve the source of each result.
- Keep live state isolated by connection and reset it on heat changes. Cover snapshots, partial updates, and missing values when touching stream logic.
- Treat persisted session fields and public model types as compatibility boundaries. Test decoding earlier payloads when changing them.

## Verification

Run `swift test` from the package root. Add offline regression tests under `Tests/KartingCoreTests` for changed behavior. For integration changes, run the relevant checks from each client checkout.

| Client | Checks |
| --- | --- |
| iOS | `make test` with an installed iOS simulator |
| Android | `./gradlew :app:testDebugUnitTest :app:assembleDebug` to exercise host JNI and compile the ARM64 library |

Report which clients you checked and any missing toolchains. When publishing a change that clients need, identify the exact revision in the handoff. Follow the [release process](README.md#releases). Each client independently pins a stable tag and commit with SwiftPM. Keep app updates separate from package releases.
