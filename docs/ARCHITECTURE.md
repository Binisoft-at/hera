# Hera: architecture

```
Packages/HeraCore     everything that can be calculated or decided, without Apple frameworks. Tests run on Linux.
  HeraBase            days, metrics, units, language (tr("English", "Deutsch"))
  HeraLoad            strain, zones, training load, muscles          HeraReadiness  recovery, stress, energy
  HeraSleep           wraps Serena's engine                          HeraBio        biological age, body values
  HeraLabs            reading and rating lab reports                 HeraJournal    questions, what helps, experiments
  HeraPrograms        plans, sessions, the Hera file                 HeraBuddy      what the buddy says and may do
  HeraGuide           explanations, signs and sources                CircleCore     keys, invitations and parcels for sharing
  HeraCore            the day, Health Score, plan, display, exchange with other apps, sharing, links, demo person, tour
Packages/SerenaCore   the files of Serena's engine that sleep needs, unchanged: both apps show the same sleep score
Shared/               design, chart drawing, faces, widget bridge (app, watch, widgets)
App/Sources           iPhone, iPad and Mac, one source tree
  Health/             Apple Health: permissions, reading, background updates. The watch compiles reader, types and units too
  Center/             HealthCenter runs the engines and publishes results; the morning message; the sign in the bar
  Store/              SwiftData: HeraStore (synced), Archive (device only), demo; CircleKeychain
  Buddy/              BuddyCenter, ChatShelf, on-device model, optional Claude client
  Link/               watch, Mac and the people somebody shares with
  Services/           start, language, keys, notifications, screens of the demo
  UI/                 the pages, one folder per area
Watch/                watch app: reads and works out the night itself, shows the iPhone's snapshot for the rest
WatchWidgets/, Widgets/   complications and widgets: show a snapshot, never calculate
relay/                a small server for sharing over the internet: a letterbox for sealed parcels. `CIRCLE_HOST` is its address
```

## The start

`HeraApp.init`: region, `InstallAge.settle()` (new, or here before Hera was made for everybody), language, then
the stores and `AppModel`. Who is new gets the Welcome, which offers the tour at its end; everybody else only the new steps of the tour
(`offerIntroduction`). One sheet at a time: `open` and the tour wait until the one before has left. Links and files wait while somebody is
introduced.

- Hera speaks the language of the device. An install from before stays German until the person chooses.
- `SiblingApps` knows which of our other apps the person has. **Everything that names one asks there first**, and texts have a version for
  people who only have Hera (`LocalText.alone`). An install from before counts as having all of them.
- `HeraRegion` is the country of the device: which emergency number and which helpline a text names.

## One number, one owner

Each score is calculated by exactly one engine and stored once per calendar day; every page, widget and watch face reads that
result. The iPhone is the one that calculates and keeps. The watch runs the same engine (`DayRun`) for the night of today, the Mac never.
Sleep belongs to Serena, Recovery to Hera. Recovery is fixed from noon on so that it doesn't move all day; only another check-in changes it
later. When the night's sleep score changes after that, the page says which one Recovery counts with (`DayRecord.sleepScoreNote`).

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
  Nights that keep an earlier one are explained with the weights of that time (`SleepDriver.weight(formula:)`).
- After "Delete health data" the file is left alone until the person lets Hera read Apple Health again.
- Never in the demo, on the tour, in previews or on the Mac, which gets the finished nights from the iPhone.

**The Health Score** (`health.v1`, `HeraCore/Health`) is a slow number beside the scores of the day: Body 40, Mind 30, Soul 30, 13 parts,
from the last six weeks: nights up to today, days up to yesterday. What isn't known has no weight. Under 18 there is none.
- `HealthWindow` collects the days, `HealthCurves` turns a mean into points, `HealthEngine` weighs them, `HealthSteps` finds at most three
  next steps with their gain. It is always calculated as a whole (at most two years) and kept as one entry `health.standing` plus four series.
  A new `HealthEngine.version` just calculates everything again.
- Maria's Mind and Soul, George's cardio, strength and consistency, and Nina's Nutrition take the place of Hera's own part
  (`HealthSisters`), so nothing counts twice. Files and rules: [SISTER-APPS](SISTER-APPS.md).
- What a person left out or put aside is in `HealthChoices`, part of the profile and only on the device.
- `HealthCenter+Standing` calculates it after the days and after every change of journal, questionnaire or lab values.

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

When an update calculates differently, or the first six weeks are over, the whole history is calculated again, and the sign in the
bar says so until it was opened.

## Where data lives

| Data | Where | Leaves the device? |
|---|---|---|
| Apple Health values, scores, Health Score, lab values, own measurements, gym sessions, questionnaire | SwiftData, device only (`cloudKitDatabase: .none`), excluded from backup: `HealthDayRow`, `DayRow`, `SeriesRow`, `BioAgeRow`, `LabReportRow`, `MeasurementRow`, `StrengthRow`, `ProfileRow`, `CacheRow` | To the owner's Mac, over the local network, when switched on. What somebody picked for a person, sealed for that person (below) |
| Profile photo | `ProfileRow.photo`: square, at most 512 pixels, without place and time | No, not even to the Mac |
| Chats | `ChatRow`, one per chat, device only. In the trash for 30 days | No. With Claude the last exchanges of the chat that goes on |
| People somebody shares with: names, keys, what they may see | iCloud Keychain (`CircleKeychain`), one item per person, never a health value. The same once more in the device's own keychain | The owner's devices, end-to-end encrypted. What they may see also in the note on the relay, sealed for the owner's devices |
| Which device this is, a random number | The device's own keychain and `UserDefaults`. It stays after deleting Hera, so the same iPhone goes on sending after a reinstall | The owner's devices, as the one that sends (`CircleLink.sender`): over iCloud Keychain and in the sealed note of every parcel. And the device's backup |
| Which people and invitations are over and done with: a random number and a day each, for 90 days | `UserDefaults` | Only into the device's backup |
| The newest numbers of a friend, what was sent last | `CircleRow`, device only, at most 30 days | Own ones as a parcel sealed for one friend: through the relay, or as a file the person hands over |
| The newest parcel for each friend | The relay: Cloudflare D1, bound to the EU, 30 days at most with the copies for restoring. No name, no IP address, no log | It is already out; only the friend's Hera can open it |
| Journal, programs, goals, arrangement | SwiftData in the private database of `iCloud.at.binisoft.hera` | The owner's iCloud |
| Snapshot for the watch | WatchConnectivity; on the watch `snapshot.json` (from the iPhone), `own.json` (the night the watch worked out) and `night.hera` (what it needs for that) in the app's Application Support, excluded from backup | No |
| What widgets and complications show | `Hera/snapshot.json` in the shared App Group of each device: scores in words, the main reason of each, energy curve, plan. No journal answers. When the check-in is the main reason for Recovery, only its name stands there, never a number, and no sentence says how the mornings were rated | No |
| Day scores for George and Nina | `Hera/sisters/scores.json` in the shared App Group, 14 days, only while one of them is there and the switch is on | No |
| Sleep numbers from Serena | read from her file in the shared App Group, kept in the device-only database (`local.serena.nights`), excluded from backup, not in the export | Only as part of the finished nights, like the scores |
| The message about the night | made on the iPhone, a local notification; iOS shows it on the watch too. What is remembered about it (day, time, what gave it away) has no health value | No |
| Files of the other apps | shared App Group, read only; kept as `FactRow`, because they disappear after 62 days | Not from Hera |
| Test notes with their pictures and files | `TestNotes/<id>/` in the app's Application Support, excluded from backup. Exported ones go after 30 days | As the ZIP file or the text the person hands over. Once connected, with one tap to the person's private repository on GitHub |
| Address and token of that task | iCloud Keychain (`SecretStore.notes`), Hera only | Only to `api.anthropic.com` |
| Claude and ElevenLabs keys | iCloud Keychain (shared access group) | Only to the service they belong to |

Apple Health data never goes to iCloud (App Store guideline 5.1.3). The first read goes newest day first, so the last weeks
are there after moments while years of history follow as long as Hera is open (Apple Health is locked together with the iPhone).

Hera can be closed at any moment. `ReadingProgress` remembers how far the past has been read, `DayCalculator.openWork` what still
has to be calculated. A part that can't be read keeps its earlier values. Older days that change later, such as a watch that syncs
after a week or a deleted workout, are found with HealthKit's anchored queries (`HealthChanges`).

**Mac**: a mirror. It finds the iPhone on the same network (`_hera._tcp`, encrypted with a key both have through the
Keychain, or with a code typed by hand) and shows its results. It calculates nothing. What friends show, it fetches from the relay itself.

**Unknown names on a lab report** go three steps, and nobody is asked: `LabWordIndex` compares words and abbreviations with the
397 markers, then the model on the device chooses among the few that fit (`LabNaming.candidates`), then Claude if the owner
agreed. A model gets the name, unit, printed range and heading, never a result, a day or the laboratory. Each answer has to pass
`LabResult.assigned` (sample, unit, plausible value), otherwise the test stays as printed. When `LabLibrary.version` goes up,
stored reports get a second look.

The Mac only deletes what the person has deleted (`LinkPlace`, `LinkEntries`): the iPhone names lab reports and values that are gone
for good, and says so when the health data were deleted. What a restored or new iPhone just doesn't have stays on the Mac, because it
can be the last copy. How far a transfer has got is kept in the archive on both sides, never in the settings: those come back with a
backup, the archive doesn't.

**Watch**: works out the night of today itself, because the iPhone may still be locked when somebody gets up. For everything else it shows the
iPhone's snapshot and sends answers and check-ins back. No database, nothing in CloudKit, nothing written to Apple Health.
- `NightWatch` asks for permission once (page "Night", behind a row on top of the scores), listens for new sleep and looks by itself around
  the usual time of getting up, for an hour after it also when the night seemed over, because it may have gone on. It reads only the kinds
  a night needs (`HealthTypes.night`).
- `NightContext` comes from the iPhone (`sendNight`, at most every few hours): the days before, what is usual, the settings. No journal
  answers, no tasks. It is good for two days and only for the same engines (`DayRun.engines`).
- `HeraSnapshot.merged` decides which numbers win: the ones that know the night. The watch sends its night to the iPhone for the widgets
  until the iPhone has its own.
- Refused, not asked, or an older version on one side: the numbers of the iPhone, as before.
- "≈" stands beside a number while the night may still go on, and goes by itself (`settlesAt`).

## Sharing

One person shows another one what they pick, both ways, without an account.
- `CircleCore`: the letters (invitation, answer, parcel; X25519 and ChaCha20-Poly1305, `KitCrypto` in the app) and the requests to the relay.
- `HeraCore/Circle`: what a person may see (`CircleTopic`, `CircleCard`), one other person (`CircleLink`), and `CircleDesk`, which decides
  everything: what is fetched, sent, tried again, kept and forgotten. Its tests let two people share over a made-up relay.
- `CircleCenter` in the app is only the desk's connection to the keychain (`CircleKeychain`), the archive (`CircleRow`), the network
  (`CircleClient`) and the pages.

What holds:

- `CircleCard` has no field for a chat, a note, a journal answer or a lab value, and none for the photo, a place or a device. New things
  can only be shared by adding a field there.
- Consent first, from 16, on every device, and again when its text changes (`CircleTexts.consentVersion`). Without it a device neither fetches
  nor sends numbers. An end and a break go out all the same.
- Only the device in `CircleLink.sender` sends numbers, because two devices with different data must not overwrite each other's cards. It is
  the one where somebody said yes, or the one they chose later. A goodbye and a break have no numbers in them and may go from any iPhone or
  iPad, so both also get through after a reinstall. The Mac fetches and shows, and never sends.
- An end or a withdrawn invitation is out of sight at once and stays in the keychain (`isEnding`) until the other side has been told.
- iCloud Keychain keeps what was written last, also from a device that didn't know the newest. So every decision has its own time
  (`CircleLink.times`), each device keeps its own copy of what it knows (`CircleShelf.known`), and puts together what it reads and what it
  knows (`joined`). Whoever is over and done with stays so for 90 days, whatever another device puts back.
- Every card also carries a note that only the person's own devices can open (`CircleLink.note`): what was decided and when. Before every
  parcel a device looks at its own box. So it learns of a break, a smaller choice or another sender even while iCloud is late or off. The
  parcel then names what the device saw there (`Hera-After`), and the relay takes it only in that place. So nothing that comes late, or
  from another device in the same second, covers what came after it. A goodbye stays on the relay until it runs out, so every other
  device finds it too.
- Whoever answers an invitation becomes an entry of their own (`CircleLink.origin`), with an ID that every device works out alike from the
  invitation and the person. So two people who answered the same invitation on two devices are both there, and a yes, a choice or an end is
  only for the one it was meant for. The invitation itself is over with the first answer, and deleting it anywhere takes nobody with it.
- An invitation that ran out stays in the list for four more days, because an answer by hand may come late. Then it is out of sight. It is
  deleted as soon as the relay says that nobody has answered, and after 25 days in any case.
- An answer that was handed over as a file counts on every device where the invitation is still open, whoever else has answered over the
  relay. Where somebody has been let in already, the file is turned down with a word. The guest waits a week for the first card.
- Decisions and a new night go out at once, other numbers at most every half hour, and once a week a card goes out without news, so it doesn't
  run out on the relay (`CircleLink.isDue`).
- An invitation is open for three days, and its answer has a box of its own on the relay. The first answer counts: that box takes one and
  afterwards only the few bytes with which the inviter closes it. They repeat the beginning of the answer that counted, so the guest can tell.
  An invitation that ran out or was taken back is closed the same way, so nobody answers into the void.
- Numbers older than 30 days are deleted when Hera is next opened.
- A file `.heracard` through the share sheet, from iPhone or iPad, is the quiet second way. While `CIRCLE_HOST` is empty it is the only one:
  then nothing calls `CircleClient`, and the Mac shows a hint.

**The relay** (`relay/src/index.js`, a Cloudflare Worker with one table). Both phones work out the number of a box and its token from their
shared key. A box holds the hash of the token, the newest parcel, a tag, the time it is deleted, and whether it was an answer. A parcel that
isn't renewed goes after 22 days and with the daily job, so that with 7 days of recovery copies at Cloudflare it is never more than the
promised 30. The IP address only counts requests per minute. What the relay can still see is in [PRIVACY.md](../PRIVACY.md). Its
limits and what they don't stop: [relay/README.md](../relay/README.md). How it gets online: [SETUP.md](SETUP.md).

## What goes on

`HeraWork` says what is going on right now, `WorkSignal` waits 0.6 seconds and `WorkSignItem` shows it in the bar. No page has a wheel or a
card of its own for it.

## The buddy

Fixed texts from the engines first, then Apple's on-device model, then Claude if the owner has added a key and agreed. The
numbers always come from the engines; a language model only words them. Changes are shown as a proposal and need a tap.

`ChatShelf` keeps the chats, `BuddyCenter` answers. When somebody goes on in an old chat, Claude gets
the last four exchanges it answered itself at most, as plain text; what was answered on the device stays there. The model on the device gets the
last two questions without the answers, because those are full of old values. Both get the numbers of today. A proposal is never stored with the chat, because it belongs to the moment it was made in.

Before anything goes to Claude, `PrivacyFilter` cuts out the person's names, e-mail addresses, phone and insurance numbers, IBANs and keys.
Claude can ask for more through tools (`HeraBuddy/Claude`), and those only give what the person allowed: health values can be held back.

## Test notes

A button on every page for whoever tries Hera out (`App/Sources/Notes`, texts and names in `HeraCore/Exchange/TestNote.swift`). It takes a
picture of the page first, then opens a note with it. `TEST_NOTES` in `Config/Base.xcconfig` switches it off for a build that goes to the
App Store.
- **iPhone and iPad**: `NotesWindow`, a second window of the scene, one level above the app. An overlay would end below every sheet. It only
  takes touches on the button, and nothing below closes when a note opens. **Mac**: a button in the bar, ⌥⌘N and a window of its own.
- `TestNoteShelf` writes with every letter. An untouched note leaves nothing behind.
- The export is one ZIP file: `Testnotizen.md` (oldest first, with page, day, version, device), the pictures by number, `Protokoll.txt` (the
  log). Only after it really went somewhere do the notes count as exported.
- **Send to Claude** (`TestNoteInbox`, `TestNoteSender`): the way all Binisoft apps share. One private repository, for each app a branch
  `inbox-<app>` with an open pull request that the app's chat follows. One tap is one commit (`hera/<yyyy-MM-dd-HHmmss>/` with `notes.md`,
  the pictures and `log.txt`) and then one comment, first line `<!-- binisoft-test-notes v1 app=hera -->`. Hera asks each time whether the
  repository is private and sends nothing otherwise. Nobody is told before the comment, so a failed attempt can start again; if the answer to
  the comment gets lost, she looks whether it is there. Repository and token are one keychain item in the shared group
  (`at.binisoft.test-notes`, `github`), so they are entered once for all apps.
- The page is noted with its name in the code (`AppPlace`, "metric:recovery"), never with something typed, such as a question to Hera.
- Pictures are written anew as JPEG with 2,000 pixels at most, so no place or time of a photo comes along. A GIF stays as it is.
- On the iPhone a tap on a picture opens `PictureMarking`, where a finger draws on it. "Done" writes the lines into the file.

## Changing the synced models

`scripts/hera/schema.py` writes `cloudkit/schema.ckdb` → CloudKit schema workflow → deploy to Production → TestFlight. New fields
have a default; nothing synced is renamed or removed. Device-only models can change freely.

## Launch arguments

`-Demo` (made-up person, in memory), `-DemoScreen <name>`, `-DemoScroll <n>`, `-DemoAppearance dark` (only with `-Demo`), `-Tour`,
`-TourStep <id>`. `-DemoAlone YES` makes the made-up person somebody without our other apps (pictures: `scripts/hera/pictures.sh alone`).
CI's lists are in `Config/ci.env`, the names in `DemoScreens.swift`:

- **Pages**: `home home:morning journal fitness biology biology:share metrics metric:<id> strain recovery sleep stress energy nutrition hrv
  bioage confidence contributor:<id> biomarkers biomarker:<id> labreport programs program newprogram workouts workout insights apps guide guide:bloodtest`.
- **Health Score**: `healthscore healthpart:<id> soulscore`. **Charts**, all on one page: `charts`.
- **Sheets**: `create checkin sleepnote daypicker arrange measurement:<id> goal experiment factor:<id> journalsetup session session:training
  labscan labscan:review import import:<kind> questionnaire settings settings:<page> profile welcome welcome:<page>`.
- **Buddy**: `buddy`, `buddy:why` (asks something), `buddy:chats` (the list), `buddy:old` (an old chat). **Tour**: `tour`, `tour:<step>`.
- **Sharing**: `people person person:<name> invite invite:file accept confirm sharechoice consent`.
- **The sign in the bar**: `work:<reading|history|calculating|lock|failed|news>`, with `-open` its explanation too.
- **Widgets**: `widgets widgets:older widgets:empty`.
- **Test notes**: `testnote` (a new one), `testnotes` (the list), `testnotes:offer` (the button after a screenshot), `testnotes:button` (the
  button above a sheet). Elsewhere the demo has no button, unless `-DemoNotes YES` is there.
- **Watch**: `scores about energy health night journal plan faces breathe breathed older older:energy empty`.
