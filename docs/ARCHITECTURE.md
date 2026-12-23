# Hera: architecture

```
Packages/HeraCore     everything that can be calculated or decided, without Apple frameworks. Tests run on Linux.
  HeraBase            days, metrics, units, language (tr("English", "Deutsch"))
  HeraLoad            strain, zones, training load, muscles          HeraReadiness  recovery, stress, energy
  HeraSleep           wraps Serena's engine                          HeraBio        biological age, body values
  HeraLabs            reading and rating lab reports                 HeraJournal    questions, what helps, experiments
  HeraPrograms        plans, sessions, the Hera file                 HeraBuddy      what the buddy says and may do
  HeraGuide           explanations and sources                       HeraCore       the day, plan, demo person, link, tour
Packages/SerenaCore   the files of Serena's engine that sleep needs, unchanged: both apps show the same sleep score
Shared/               design, charts, faces, widget bridge (app, watch, widgets)
App/Sources           iPhone, iPad and Mac, one source tree
  Health/             Apple Health: permissions, reading, background updates
  Center/             HealthCenter runs the engines and publishes results
  Store/              SwiftData: HeraStore (synced), Archive (device only), demo
  Buddy/              on-device model, optional Claude client, chat
  Link/               watch and Mac connections
  UI/                 the pages, one folder per area
Watch/, WatchWidgets/, Widgets/   watch app, complications, widgets: show a snapshot, never calculate
```

## One number, one owner

Each score is calculated in exactly one place and stored once per calendar day; every page, widget and watch face reads that
result. Sleep belongs to Serena, Recovery to Hera. Recovery is fixed from noon on so that it doesn't move all day; only
another check-in changes it later. When the night's sleep score changes after that, the page says which one Recovery counts with
(`DayRecord.sleepScoreNote`).

**A night that goes on.** Before five in the morning, less than half of the needed sleep is no night yet (`DayRecord.isNightRunning`):
no sleep score, no Recovery, no debt. Stress and Energy still use the hours there are.

**Sleep from Serena.** Hera has Serena's engine, but Serena also knows her diary, her goal and her week. So on iPhone and iPad she
leaves her numbers in `<app group>/Serena/hera/sleep.json` (format: docs/HERA.md in her repository), and for a night in that file
they win: score and parts, asleep, need, base need, debt, bank, falling asleep and waking up, and tonight's need. Everything else about
a night stays Hera's, from Apple Health.
- `SerenaFile` reads and checks, `SerenaBook` keeps, `SleepNight.take` puts the numbers into the night. A part she left out is
  missing, not zero. Where Hera's own reason comes to another grade, the page says that Serena rated the part.
- Serena only writes once `<app group>/Hera/` exists. `WidgetBridge.makeFolder` makes it at the first start.
- A night of one block with nothing around it has no time in bed (`SleepNight.knowsTimeInBed`), so sleeping through isn't rated.
- Hera looks at launch, when she comes to the front, on `at.binisoft.serena.hera.changed` and before every calculation, and reads
  only a file with a new date.
- The file reaches back 62 days. Older nights stay in the book as they were, so no number changes because of its age. A night that is
  missing within those days is gone, unless a night of the file couldn't be read.
- No file: everything taken from it goes, and the days are calculated again. A file Hera can't read changes nothing and is shown on
  the page of the connected apps.
- Serena counts all nights with the clock of the device. Nights slept with another clock keep what was counted there.
- A higher `scoreVersion` is taken for its nights, without points for the parts, and the page says so.
- After "Delete health data" the file is left alone until the person lets Hera read Apple Health again.
- Never in the demo, on the tour, in previews or on the Mac, which gets the finished nights from the iPhone.

**The message in the morning.** One of the two apps tells the person about the night, and that is Hera. Serena owns the alarm and the
question on the watch, and speaks about the night only where Hera doesn't. They leave each other word in the App Group, without any
health value:
- `Serena/hera/wake.json` (Serena writes, `SerenaWake` reads): the day, the first sign of being up and what it was, her next alarm.
- `Hera/morning.json` (Hera writes, `MorningFile`): `sends` is true when the message is switched on and iOS allows it. Written on every
  day Hera runs, so an old file means that Hera is gone.
- `WakeState` decides whether the night is over, from the sleep in Apple Health, Serena's file, steps, workouts and whether the iPhone is
  in use. In doubt somebody is asleep. `MorningStep` makes sure there is one message, takes back one that is waiting when the night goes
  on, and changes one that is still lying there without a sound. `MorningMessage` words it with the numbers of the pages.
- `MorningCenter` in the app collects the signs and sends. It looks when a calculation has ended, when Hera comes to the front and when
  Serena has written. iOS decides when Hera may run in the background, and Apple Health can only be read while the iPhone is unlocked.
- Whoever has had the finished night on the screen for twenty seconds gets no message about it.

Hera makes `<app group>/Hera/` at her first start on iPhone and iPad (`WidgetBridge.makeFolder`). Serena may rely on it as the sign
that Hera is on the device.

A day keeps the time zone it was first read in, and days around a flight are longer or shorter than 24 hours (`DaySpans`). Nights
are judged by the clock of the place where they were slept (`WallClock`), so the past looks the same from anywhere.

`DayModes` knows the kind of every day: sick and travelling can go on until the next choice (`sick onwards` in the store), a bare
`sick` and a rest day are for one day. Everything that asks for the kind of a day reads it there. An empty `modeRaw` means that
nothing was chosen on that day. An answer to the journal question "Sick" wins over the choice of the same day, so whoever stores a newer
choice replaces an answer that says the opposite (`DayModeChoice.isContradicted`).

Values are kept in one unit. Only glucose is shown in two: `MetricID.shownFactor` and `shownUnit` follow the unit of the person.

When an update calculates differently, or the first six weeks are over, the whole history is calculated again, and Home says so.

## Where data lives

| Data | Where | Leaves the device? |
|---|---|---|
| Apple Health values, scores, lab values, own measurements, gym sessions, questionnaire | SwiftData, device only (`cloudKitDatabase: .none`), excluded from backup | Only to the owner's Mac, over the local network, when switched on |
| Journal, programs, goals, arrangement | SwiftData in the private database of `iCloud.at.binisoft.hera` | The owner's iCloud |
| Snapshot for the watch | WatchConnectivity, the watch app's own folder, excluded from backup | No |
| What widgets and complications show | shared App Group of each device: scores in words, the main reason, energy curve, plan. No journal answers | No |
| Sleep numbers from Serena | read from her file in the shared App Group, kept in the device-only database (`local.serena.nights`), excluded from backup, not in the export | Only as part of the finished nights, like the scores |
| The message about the night | made on the iPhone, a local notification; iOS shows it on the watch too. What is remembered about it (day, time, what gave it away) has no health value | No |
| Day files of the other apps | `iCloud.at.binisoft.shared`, read only | The owner's iCloud |
| Claude and ElevenLabs keys | iCloud Keychain (shared access group) | Only to the service they belong to |

Apple Health data never goes to iCloud (App Store guideline 5.1.3). The first read goes newest day first, so the last weeks
are there after moments while years of history follow as long as Hera is open (Apple Health is locked together with the iPhone).

Hera can be closed at any moment. `ReadingProgress` remembers how far the past has been read, `DayCalculator.openWork` what still
has to be calculated. A part that can't be read keeps its earlier values. Older days that change later, such as a watch that syncs
after a week or a deleted workout, are found with HealthKit's anchored queries (`HealthChanges`).

**Mac**: a mirror. It finds the iPhone on the same network (`_hera._tcp`, encrypted with a key both have through the
Keychain, or with a code typed by hand) and shows its results. It calculates nothing.

**Unknown names on a lab report** go three steps, and nobody is asked: `LabWordIndex` compares words and abbreviations with the
397 markers, then the model on the device chooses among the few that fit (`LabNaming.candidates`), then Claude if the owner
agreed. A model gets the name, unit, printed range and heading, never a result, a day or the laboratory. Each answer has to pass
`LabResult.assigned` (sample, unit, plausible value), otherwise the test stays as printed. When `LabLibrary.version` goes up,
stored reports get a second look.

The Mac only deletes what the person has deleted (`LinkPlace`, `LinkEntries`): the iPhone names lab reports and values that are gone
for good, and says so when the health data were deleted. What a restored or new iPhone just doesn't have stays on the Mac, because it
can be the last copy. How far a transfer has got is kept in the archive on both sides, never in the settings: those come back with a
backup, the archive doesn't.

**Watch**: gets the snapshot from the phone, sends answers and check-ins back. No database of its own.

## The buddy

Fixed texts from the engines first, then Apple's on-device model, then Claude if the owner has added a key and agreed. The
numbers always come from the engines; a language model only words them. Changes are shown as a proposal and need a tap.

## Changing the synced models

`scripts/hera/schema.py` writes `cloudkit/schema.ckdb` → CloudKit schema workflow → deploy to Production → TestFlight. New fields
have a default; nothing synced is renamed or removed. Device-only models can change freely.

## Launch arguments

`-Demo` (made-up person, in memory), `-DemoScreen <name>`, `-DemoAppearance dark` (only with `-Demo`), `-Tour`,
`-TourStep <id>`. CI's list is in `Config/ci.env`. Widgets: `widgets`, `widgets:older`, `widgets:empty`, each further down with
`-DemoScroll <n>`. Watch: `scores`, `energy`, `journal`, `plan`, `breathe`, `older`, `older:energy`, `empty`, `breathed`.
