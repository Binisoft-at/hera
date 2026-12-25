<p align="center"><img src="design/icon-1024.png" width="128" alt="Hera icon"></p>

# Hera – Your Health Buddy

App Store name **Hera - Your Health Buddy** · home-screen name **Hera** · bundle ID `at.binisoft.hera`

Hera reads your health data and tells you three things first: **Strain, Recovery and Sleep**. Behind them are stress, energy,
nutrition, muscles, training plans, lab values, a biological age, and a slow Health Score of Body, Mind and Soul. German and English,
like the device. iPhone, iPad, Mac, Apple Watch and widgets.

Hera is not a medical device. Her numbers are careful estimates, and every one of them can be opened to see how it is made.

## What's in it

- **Home**: the three rings, stress, energy, the day's plan and a daily note from the Hera Buddy.
- **Journal**: morning and evening questions, own questions, and what really helped you after a few weeks.
- **Fitness**: load over time, muscles, zones, and **programs** (own ones, built-in ones, or written by another AI and
  imported as CSV) with spoken guidance.
- **Biology**: biological age with its range, lab reports from photo or PDF, body values, how sure Hera is.
- **Health Score**: Body, Mind and Soul over the last six weeks, with up to three next steps that fit your goals.
- **Hera Buddy**: explains the page you are on and keeps every chat on the device. Works without the internet; Claude only with your own
  key and your consent.
- **Together**: show people you trust the numbers you choose. Hera sends them by herself, encrypted end to end, through a small relay that
  can't read them. A file by hand works too. Off until you use it.
- **Apple Watch**: works out the night itself, also while the iPhone is still locked.
- **One central +** for everything new, "Import my data" on every empty page, Undo on every change.
- **Tour**, hints, "Where your data lives", an app log you can copy.

How the numbers are made: [docs/ALGORITHMS.md](docs/ALGORITHMS.md). What other Binisoft apps can add:
[docs/SISTER-APPS.md](docs/SISTER-APPS.md).

## Privacy in short

Apple Health data, scores and lab values stay in a database on the device, outside iCloud. Journal, programs and goals sync
through the owner's private iCloud. Your own devices work out every number, not a server. What somebody shares with a person lies on
Binisoft's relay in the EU for 30 days at most, encrypted end to end. There are no accounts and no analytics.
The whole text: [PRIVACY.md](PRIVACY.md). This repository contains no personal data; everything in demo mode is made up.

Help: [SUPPORT.md](SUPPORT.md).

## Repo layout

| Path | What |
|---|---|
| `project.yml` | XcodeGen spec. `Hera.xcodeproj` is generated, never committed |
| `Makefile` | `make test`, `make check`, `make generate`, `make build-ios`, `make build-mac`, `make build-watch`, `make open` |
| `Config/` | `Base.xcconfig` (every identifier), `ci.env` (CI settings), Info.plist + entitlements per platform |
| `Packages/HeraCore` | All logic that needs no Apple frameworks: scores, labs, programs, journal, buddy, import. Swift Testing, runs on Linux |
| `App/Sources`, `App/Resources` | iOS + macOS app (one source tree, two targets), with the SwiftData models and the stores in `Store/` |
| `Shared/` | Design, charts, watch faces and the widget bridge: for the app, the watch and the widgets |
| `Watch/`, `WatchWidgets/` | Apple Watch app (embedded in the iOS app) and its complications |
| `Widgets/` | Home and Lock Screen widgets |
| `relay/` | The relay for sharing over the internet: a letterbox for encrypted parcels at Cloudflare. `CIRCLE_HOST` in `Config/Base.xcconfig` is its address; without one people hand files over themselves |
| `Packages/SerenaCore` | The sleep engine of the Binisoft app Serena: a copy, only changed by `scripts/hera/sync-serena.sh` |
| `Vendor/BinisoftKit` | Shared Binisoft kit – synced from the handbook, never edited here |
| `scripts/ci`, `.github/workflows` | CI – synced from the handbook, never edited here |
| `cloudkit/schema.ckdb` | CloudKit schema (imported by the CloudKit schema workflow) |
| `docs/` | [SETUP](docs/SETUP.md), [ARCHITECTURE](docs/ARCHITECTURE.md), [IMPORT](docs/IMPORT.md), [TOUR](docs/TOUR.md), [ALGORITHMS](docs/ALGORITHMS.md), [DESIGN](docs/DESIGN.md), [REVIEW](docs/REVIEW.md), [SISTER-APPS](docs/SISTER-APPS.md) |
| `.binisoft-handbook` | The handbook version this app follows |

## Build and check

```bash
make check      # no Mac: Core tests (Docker swift:6.2-noble or a toolchain) + syntax of the app code
make test       # Core tests with a local Swift
make open       # Mac: generate the project and open Xcode
```

To run signed on your own devices, copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig`
and set `DEVELOPMENT_TEAM`.

## CI and TestFlight

- **CI** (every push to `main`, PRs): Core tests on Linux, then unsigned macOS and iOS builds (with
  the watch app and widgets). `[screenshots]` in the commit message adds simulator screenshots.
  Results: `git fetch origin ci-output && git show origin/ci-output:ci/status.txt`.
- **TestFlight** (manual, `v*` tag, or `[testflight]` in the commit message): archive, check
  entitlements, upload; build number = run number. Results on the `ci-testflight` branch.
- **CloudKit schema** (manual): imports `cloudkit/schema.ckdb` into Development; then deploy to
  Production in the CloudKit Console.
- **Relay** (manual): tests of `relay/`; with the tick it also puts the relay online.
- **App Store Connect status** (manual): processing state of the latest builds.

Setup (portal, App Store Connect, secrets, CloudKit, relay): [docs/SETUP.md](docs/SETUP.md).

## Rights

© Binisoft. All rights reserved. The code is public so that it can be read and checked; that is not a licence to use, copy or
publish it. Security reports: [SECURITY.md](SECURITY.md). Notices: [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
