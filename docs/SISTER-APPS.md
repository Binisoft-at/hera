# What the other Binisoft apps and Hera tell each other

Hera works without any of this. Every file makes one part of her numbers better. The apps talk through files in the shared App Group
`group.at.binisoft.shared`: on one device, not in iCloud, and nobody opens another app's database. Hera says the name of an app only to
people who have it (`SiblingApps`).

## The files

| File in the group | Who writes | What Hera does with it |
|---|---|---|
| `<App>/exchange/days/<day>.json` | all of them, exchange format v1, the same Thalia reads | facts of a day, see below. Hera writes none herself |
| `Serena/hera/sleep.json`, `Serena/hera/wake.json` | Serena | her sleep numbers win, and whether somebody is up ([ARCHITECTURE](ARCHITECTURE.md)) |
| `Maria/hera/score.json` | Maria: `mind`, `soul` | the parts "How you feel" and "Calm and meaning" of the Health Score |
| `Nina/hera/score.json` | Nina: `nutrition` | takes the place of Hera's own Nutrition score, with her parts |
| `George/hera/fitness.json` | George | the part "Fitness" of the Health Score, and his own number wherever it says "Fitness Score" |
| `Hera/sisters/scores.json` | Hera, for George and Nina | 14 days: Recovery, Sleep, Stress, Energy, Strain with its target, Nutrition, mood, sleep, HRV, resting heart rate, kind of day |
| `Hera/morning.json` | Hera, for Serena | whether Hera sends the message about the night |

Each app says that something is new with the Darwin notification `at.binisoft.<app>.hera.changed`, Hera with
`at.binisoft.hera.sisters.changed`. All of these files stay out of the backup, are written atomically and only when something has changed,
and never by the demo, the tour or the watch.

### `score.json` (Maria, Nina)

`v, source, appVersion, writtenAt, scoreVersion, scores[]` for today and the 61 days before, read by `SisterScoreFile`.
- A day the app can't judge is left out. It is never 0.
- `value` 0 to 100, `confidence` low, medium or high, `isRunning` while the day isn't over (such a day never counts in the Health Score),
  `parts` with `id, value, weight, en, de`, `tip` only on the newest day, with a `url` in the app's own scheme.
- **Maria**: a value is the rolling estimate of the seven days that end on that day. So Hera takes it as it is and never smooths it again.
  A day is missing below 40 % coverage or without anything she was told. She writes only while she is open, so the newest day can be some
  days old; Hera shows the date, counts it fully for 14 days and lets it fade until day 42. `connection` in her Soul has the people in
  it, so Hera doesn't count them a second time.
- **Nina**: one value per diary day. Part ids are Hera's `NutritionPart` where they mean the same; others are shown with their `en` and `de`.
- Neither puts anything from Apple Health, a diary text, a chat or a note into it. A switch in the app deletes the file.

### `fitness.json` (George)

`HeraFitnessFormat.swift` is George's file, copied as it is; so is `HeraScoresFormat.swift` for the way back. His score moves over weeks.
- **His part `recovery` is made of Hera's own scores and `body` of weight.** So his whole number never goes into the Health Score, because
  it would count twice and run in a circle. `HeraFitnessParts` takes only `cardio`, `strength` and `consistency`, weighted by his training
  goal, as the mean of the last 14 days, and needs two of the three. Without them Hera uses her own fitness part.
- No confidence in the file: 80 % coverage and more is high, 60 % medium, else low.

### `scores.json` (Hera)

Written by `SisterScoresOut` only on iPhone and iPad and only while `George/` or `Nina/` exists. The switch is on the page "Binisoft apps"
and on by default. Off, or "Delete health data", deletes the file. The Health Score is never in it, because parts of it come from them.
On sick and rest days the target starts at 0 and `mode` says why.

## What Hera uses of the day files

`AppFacts.combine` sorts the facts. Only facts with `origin` "app" count, each id once; what an app has from Apple Health Hera reads there.

| App | Used | Kept, but in no number yet | Left out on purpose |
|---|---|---|---|
| George | nothing: workouts come from Apple Health (`GeorgeSessionID`) and his CSV file | finished workouts, `training_min`, `cardio_min`, `session_effort`, `energy_before`, `hard_sets`, `volume_kg`, `muscle_load` | `fitness_score`, `fitness_strength`, `fitness_consistency` (one source: `fitness.json`) |
| Nina | `kcal`, protein, carbs, fat, water, weight, the food checks; `kcal_target`, `protein_target_g`, `fiber_g`, `sugar_g`, `saturated_fat_g`, `sodium_mg`, `caffeine_mg`, `alcohol_g` as sums of the day | `first_meal`, `last_meal`, the time of a coffee or a drink | `nutrition_score`, `nutrition_final` (one source: `score.json`) |
| Maria | the kind of a session, `mindful_min` | `mood_before`, `mood_after` | `mind_score`, `soul_score` (one source: `score.json`) |
| Theo | finished tasks with their time, focused time | `ph_planned`, `tasks_overdue` | |
| Finn | spending by category, only for patterns | | every other figure, `spend_total` too |
| Serena | nothing: her nights come from `sleep.json` | hours, quality, bedtime, getting up and habits from her diary, `sleep_latency_min`, `awake_min`, `morning_energy`, `sleep_debt_h`, `bedtime_spread_min` | |

## The orders

How to use one: open a session for the app, paste the block, done.

| App | State of the order | What it improves |
|---|---|---|
| George | **delivered** with George 2.0 | not used yet, see below |
| Nina | there since Nina 1.9.0 (76); her own sample is a test here | the Nutrition score and its targets, patterns. Times of coffee and meals wait for a use |
| Maria | there since Maria 1.1.0 (35); her own sample is a test here | spoken guides (shared voice key); minutes and moods wait for a use |
| Theo | open | mental load, needs a use in Hera too |
| Finn | open, optional | patterns only, never a score. Hera leaves `spend_total` out until then |
| Serena | delivered with five extras of her own choice; `awakenings` and `nap_min` are not among them | nothing yet, the sleep numbers come in their own file |
| Thalia | open. She already knows Serena's extras (1.18) | goals can follow Hera's numbers |

## George

His order is done. Every finished workout brings `workout.done` and `cardio.done` with `value` in minutes, and `session_effort` (1 to 10),
`energy_before` (1 to 5), `hard_sets`, `volume_kg` and one `muscle_load` per muscle, with the UUID of the workout in the id
(`hard_sets-<UUID>`, `muscle_load-<UUID>-<muscle>`) and the muscle in `ref` (`muscle-chest`).

**Hera doesn't calculate with them yet.** Strain and the freshness of the muscles take a workout from Apple Health with the effort rated
there, and the sets from George's CSV file (`StrengthRow`). `AppFacts` keeps the new facts as one sum or one last value per day, and
`muscle_load` even without the muscle. To use them it has to keep them per workout and muscle, join them with the workout by its UUID and give
a CSV of the same workout the first place, so that nothing counts twice. That changes Strain, so it needs a new `strain` version.

## Nina

````markdown
# Order: Nina tells Hera about caffeine, alcohol, meal times and targets (Binisoft exchange, format v1)

Hera is Binisoft's new health app. It reads the day files Nina already writes for Thalia. For sleep and stress it needs a few
more figures. The format stays v1; Thalia ignores the new metrics. Work by the handbook and CLAUDE.md: short plan in
docs/THALIA.md, logic in `ThaliaFeed` with tests, version up, TestFlight, short report. Unclear: ask.

## 1. Format file
Replace `ExchangeFormat.swift` with Thalia's copy, verbatim:
https://github.com/Binisoft-at/thalia/blob/main/Packages/ThaliaCore/Sources/ThaliaCore/ExchangeFormat.swift
New metric names are strings in `ThaliaFeed`, not entries in the table.

## 2. New facts (`kind` "value", `origin` "app", only eaten entries, Nina's diary day)
One per day, id `<metric>-<day>`, same rules as `kcal` (left out when no entry has the value; a real 0 stays 0):
`fiber_g`, `sugar_g`, `saturated_fat_g` (0.1 g), `sodium_mg` (whole mg).

One per entry, because the time matters (Hera adds them up):
- `caffeine_mg` and `alcohol_g`: only entries with more than 0; id `<metric>-<entry UUID>`; `at` = time of the entry.

One per day, clock times as minutes after midnight (0-1439), unit "Uhrzeit":
- `first_meal`, `last_meal`: earliest and latest eaten entry with at least 50 kcal; `at` = the real time (after midnight the date
  is the next day, the diary day stays).

The day's own targets as Today shows them, only on days with `logged`:
- `kcal_target` (kcal), `protein_target_g` (g).

`ref` = the metric, `refTitle` German. `source.json`: add them as refs of kind "metric".

```json
{"v":1,"source":"nina","day":"2026-11-22","generatedAt":"2026-11-22T21:10:00+01:00","facts":[
 {"id":"protein_target_g-2026-11-22","kind":"value","metric":"protein_target_g","value":150,"unit":"g","ref":"protein_target_g","refTitle":"Protein-Ziel","origin":"app"},
 {"id":"caffeine_mg-5D2E0000-0000-4000-8000-000000000001","kind":"value","metric":"caffeine_mg","value":80,"unit":"mg","ref":"caffeine_mg","refTitle":"Koffein","at":"2026-11-22T08:10:00+01:00","origin":"app"},
 {"id":"caffeine_mg-5D2E0000-0000-4000-8000-000000000002","kind":"value","metric":"caffeine_mg","value":60,"unit":"mg","ref":"caffeine_mg","refTitle":"Koffein","at":"2026-11-22T15:30:00+01:00","origin":"app"},
 {"id":"fiber_g-2026-11-22","kind":"value","metric":"fiber_g","value":28.5,"unit":"g","ref":"fiber_g","refTitle":"Ballaststoffe","at":"2026-11-22T20:05:00+01:00","origin":"app"},
 {"id":"last_meal-2026-11-22","kind":"value","metric":"last_meal","value":1205,"unit":"Uhrzeit","ref":"last_meal","refTitle":"Letzte Mahlzeit","at":"2026-11-22T20:05:00+01:00","origin":"app"}]}
```

## 3. Tests
Two coffees give two facts with their times; decaf with 0 mg gives none; a snack at 00:30 with day start 3:00 is `last_meal` 30 in
the file of the day before; deleted, planned and skipped entries never count; the six old metrics and five checks unchanged.

## Rules
**Nothing from Apple Health.** No food names: only numbers and times. Same switch "An Thalia liefern". No CloudKit schema change.
Never on the watch, never from demo, tour or in-memory stores. Public repo: neutral examples.

## Report
Version and build, delivered metrics, anything Nina cannot know.
````

## Maria

````markdown
# Order: Maria tells Hera how long a session was and how it felt, and shares the voice key (Binisoft exchange, format v1)

Hera is Binisoft's new health app. It reads the day files Maria already writes for Thalia. The format stays v1; Thalia ignores the
new metrics. Work by the handbook and CLAUDE.md: plan in docs/THALIA_EXCHANGE.md, logic in `MariaExchange` with tests, short report.

## 1. Format file
Replace `ExchangeFormat.swift` with Thalia's copy, verbatim:
https://github.com/Binisoft-at/thalia/blob/main/Packages/ThaliaCore/Sources/ThaliaCore/ExchangeFormat.swift

## 2. Facts
- The existing `habit.done` of a session gets `value` = minutes (1 decimal) and `unit` = "min". Id, ref, title and `at` (= start)
  stay.
- New, `kind` "value", `origin` "app", only when the owner chose a mood (0 = none, leave out):
  `mood_before` with `at` = start and `mood_after` with `at` = end, value 1-5 (1 heavy ... 5 bright),
  id `<metric>-<session uuid>`, `ref` = the session's ref (`kind-breathing`).
- Notes never go out.

```json
{"v":1,"source":"maria","day":"2026-11-22","generatedAt":"2026-11-22T12:52:00+01:00","facts":[
 {"id":"mindful_min-2026-11-22","kind":"value","metric":"mindful_min","value":5.5,"unit":"min","ref":"mindful_min","refTitle":"Achtsame Minuten","origin":"app"},
 {"id":"mood_before-0f3a0000-0000-4000-8000-000000000001","kind":"value","metric":"mood_before","value":2,"ref":"kind-breathing","refTitle":"Atmung","title":"Stimmung davor","at":"2026-11-22T12:45:00+01:00","origin":"app"},
 {"id":"session-0f3a0000-0000-4000-8000-000000000001","kind":"habit.done","ref":"kind-breathing","refTitle":"Atmung","title":"Vier-Sieben-Acht","value":5.5,"unit":"min","at":"2026-11-22T12:45:00+01:00","origin":"app"},
 {"id":"mood_after-0f3a0000-0000-4000-8000-000000000001","kind":"value","metric":"mood_after","value":4,"ref":"kind-breathing","refTitle":"Atmung","title":"Stimmung danach","at":"2026-11-22T12:50:30+01:00","origin":"app"}]}
```

## 3. Share the ElevenLabs key with the other Binisoft apps
Today the key is saved without `kSecAttrAccessGroup`, so it sits in Maria's own group and no other app can read it.
- Info.plist (iOS, macOS): `SharedKeychainGroup` = `$(SHARED_KEYCHAIN_GROUP)`. The entitlement already lists the group.
- Save and read the key as: service `at.binisoft.shared`, account `elevenlabs.apiKey`, access group = that value, synchronizable,
  `kSecAttrAccessibleAfterFirstUnlock`, on macOS `kSecUseDataProtectionKeychain`.
- Read order: shared item, then the old one (service `at.binisoft.maria`). Found only the old one: write it to the shared group
  once, and delete the old item only after the new one can be read back.
- No team prefix in the value (unsigned build): keep the old behaviour.
- Settings > Voice: "This key is also used by your other Binisoft apps." Deleting it removes it for all of them; say so.

## 4. Tests
A session without mood has no mood facts; minutes on `habit.done` equal the session; `mindful_min`, ids, refs and days unchanged.

## Rules
Nothing from Apple Health. Same switch `thalia.deliver`. **No change to stored properties of `@Model` classes.** Never on the watch,
never from demo, screenshot or in-memory stores. Public repo: neutral examples; never log the key.

## Report
Version and build, whether the key moved on iPhone and Mac.
````

## Theo

````markdown
# Order: Theo tells Hera what is planned and what is overdue (Binisoft exchange, format v1)

Hera is Binisoft's new health app. It reads the day files Theo already writes for Thalia. From finished tasks and power-hours it sees
what was done; it also needs what was **planned**, to say in the morning whether the day fits the recovery. The format stays v1;
Thalia ignores the new metrics. Work by the handbook and CLAUDE.md: plan in docs/thalia-exchange.md, logic in `TheoExchange` with
tests, version up, TestFlight, short report.

## 1. Format file
Replace `ExchangeFormat.swift` with Thalia's copy, verbatim:
https://github.com/Binisoft-at/thalia/blob/main/Packages/ThaliaCore/Sources/ThaliaCore/ExchangeFormat.swift

## 2. Two facts per day (`kind` "value", `origin` "app", no `at`, no `thalia`)
- `ph_planned`: power-hours of all tasks whose planned day **or** deadline day is this day, finished or not, counted like the day
  review (a parent does not count again when its subtasks have their own). Id `ph_planned-<day>`, unit "PH".
- `tasks_overdue`: tasks that at the end of the day (for today: now) were past their deadline, not finished, not deleted, in an
  active group. Worked out from `createdAt`, `completedAt`, `deletedAt` and the deadline as they are now, so every device gets the
  same number. Id `tasks_overdue-<day>`.
- Only for days since the first task in Theo, today included, no future days. A real 0 is written.
- No task titles in these facts.

```json
{"v":1,"source":"theo","day":"2026-11-22","generatedAt":"2026-11-22T18:04:05+01:00","facts":[
 {"id":"ph_planned-2026-11-22","kind":"value","metric":"ph_planned","value":6.5,"unit":"PH","ref":"ph_planned","refTitle":"Geplante Power-Hours","origin":"app"},
 {"id":"tasks_overdue-2026-11-22","kind":"value","metric":"tasks_overdue","value":3,"ref":"tasks_overdue","refTitle":"Überfällige Aufgaben","origin":"app"}]}
```

## 3. Tests
A task moved from Monday to Tuesday leaves Monday's plan; a task finished late counts as overdue on the days before; parent and
subtasks are not counted twice; the sum of `ph` and all old ids, refs and days unchanged. The day stamp (`dayStamps`) must also
react to changes of open tasks.

## Rules
Same switch "An Thalia liefern". No CloudKit schema change. Never on the watch, never from demo or in-memory stores. Public repo:
made-up sample text only.

## Report
Version and build; say if the day rewrite became slower with many open tasks.
````

## Finn (optional)

````markdown
# Order: Finn writes the day's total, also when it is zero (Binisoft exchange, format v1)

Hera is Binisoft's new health app. It looks for patterns between spending and stress or sleep. Today a day without spending has no
file, so Hera cannot tell "nothing spent" from "Finn doesn't know". One fact per day fixes that. The format stays v1; Thalia ignores
the new metric, so its "Ausgaben" do not count twice.

## 1. Format file
Replace `ExchangeFormat.swift` with Thalia's copy, verbatim:
https://github.com/Binisoft-at/thalia/blob/main/Packages/ThaliaCore/Sources/ThaliaCore/ExchangeFormat.swift

## 2. One fact per day (`kind` "value", **not** "spending")
`spend_total`: the owner's own expenses of the day in EUR, two decimals, exactly the sum of all `spending` facts Finn would write with
"All spending per day" on. Id `spend_total-<day>`. For every day from the first own booking (at most 62 days back) up to and including
today, also with value 0. Only while "All spending per day" is on.

```json
{"v":1,"source":"finn","day":"2026-11-22","generatedAt":"2026-11-22T20:00:00+01:00","facts":[
 {"id":"spend_total-2026-11-22","kind":"value","metric":"spend_total","value":0,"unit":"EUR","ref":"spend_total","refTitle":"Ausgaben gesamt","origin":"app"}]}
```

## 3. Tests
A day without bookings has `spend_total` 0; the total equals the sum of the categories; shared and other people's bookings never count;
bank duplicates waiting for a decision count once; all old facts unchanged.

## Rules
No payees, no notes, no income, no net worth for Hera. EUR households only. No change to the CloudKit data format. Never from the demo.
Public repo: neutral examples.

## Report
Version and build.
````

## Serena

Her sleep numbers don't come this way: they contain values from Apple Health and stay on the device, in `Serena/hera/sleep.json`.

````markdown
# Order: Serena delivers sleep to Thalia and Hera (Binisoft exchange, format v1)

If order 3.7 "Serena liefert Thalia Schlaf-Daten" from Thalia's docs/CONNECTED_APPS.md is not built yet, build that first; it stays valid
word for word. This order only adds what Hera, Binisoft's new health app, can use as well. The format stays v1; Thalia ignores the new
metrics. Hera reads the measured night from Apple Health itself. From Serena it wants what only the owner knows: how the night felt.

## 1. Format file
`ExchangeFormat.swift` = Thalia's copy, verbatim:
https://github.com/Binisoft-at/thalia/blob/main/Packages/ThaliaCore/Sources/ThaliaCore/ExchangeFormat.swift

## 2. More facts per night (`kind` "value", `origin` "app"), only if Serena has them; never estimate
| metric | value | `at` |
|---|---|---|
| `morning_energy` | how rested, 1-5 (convert other scales, say how) | time of the answer |
| `awakenings` | times awake that the owner entered | wake-up |
| `sleep_latency_min` | minutes to fall asleep that the owner entered | falling asleep |
| `nap_min` | one fact per nap, minutes, **day of the nap** | end of the nap |

- Id `<metric>-<day>`, naps `nap_min-<nap UUID>`. `ref` = the metric. The night belongs to the wake-up day.
- Naps stay out of `sleep_h`.

```json
{"v":1,"source":"serena","day":"2026-11-22","generatedAt":"2026-11-22T07:10:00+01:00","facts":[
 {"id":"awakenings-2026-11-22","kind":"value","metric":"awakenings","value":2,"ref":"awakenings","refTitle":"Aufgewacht","at":"2026-11-22T06:50:00+01:00","origin":"app"},
 {"id":"sleep_quality-2026-11-22","kind":"value","metric":"sleep_quality","value":4,"ref":"sleep_quality","refTitle":"Schlafqualität","at":"2026-11-22T06:50:00+01:00","origin":"app"},
 {"id":"morning_energy-2026-11-22","kind":"value","metric":"morning_energy","value":3,"ref":"morning_energy","refTitle":"Energie am Morgen","at":"2026-11-22T07:05:00+01:00","origin":"app"}]}
```

## Rules
**Nights and numbers that come from Apple Health never go out**, also not through a score or a goal calculated from them. Switch "An Thalia
liefern", default on, synced. No CloudKit schema change. Never on the watch, never from demo or in-memory stores. Neutral examples.

## Report
Where Serena's nights come from (typed, own recording, Apple Health), whether `bedtime` is falling asleep or going to bed, which of the
eight metrics and which habits are delivered, version and build. Please also send the link to the repo.
````

## Thalia

````markdown
# Order: Thalia knows Hera (Binisoft exchange, format v1)

Hera is Binisoft's new health app. It reads the same day files as Thalia and writes a few habits of its own (folder `Hera`, source `hera`,
only `habit.done`). George, Nina, Maria, Theo, Finn and Serena add metrics only Hera uses. Thalia keeps ignoring them; it should just not
list each one as a problem. No format change, v stays 1.

## 1. ExchangeFormat.swift (additions only)
A second list next to `table`: `public static let extended: [ExchangeMetric]` with the metrics below. `named(_:)`, `knownMetric` and `isKnown`
keep using **only** `table`, so nothing new shows up in "Aus den Apps", in the measure editor or in the prompt.
session_effort, energy_before, hard_sets, volume_kg, muscle_load, fiber_g, sugar_g, saturated_fat_g, sodium_mg, caffeine_mg, alcohol_g,
first_meal, last_meal, kcal_target, protein_target_g, mood_before, mood_after, ph_planned, tasks_overdue, spend_total, nap_min, awakenings,
sleep_latency_min, morning_energy.

## 2. "Was kommt an" and "Verbundene Apps"
Facts with an `extended` metric are not listed one by one and do not count as "unbekannte Art". One line per app and day:
"12 Werte für Hera". Really unknown kinds and metrics stay visible as today.

## 3. Hera as a source
`AppDayDigest.preferredOrder` gets "hera" after "serena". Fixtures: `Hera/exchange/source.json` and one day.

```json
{"v":1,"source":"hera","day":"2026-11-22","generatedAt":"2026-11-22T21:40:00+01:00","facts":[
 {"id":"journal-2026-11-22","kind":"habit.done","ref":"journal","refTitle":"Journal ausgefüllt","at":"2026-11-22T21:38:00+01:00","origin":"app"}]}
```

## 4. Question for Bini (do not build without an answer)
Should `catalog.json` also carry a measure's target (`"target":">=7"`)? Then Hera could show "your goal in Thalia: 7 h". Today the catalog
is structure only. If yes: an optional field on `MeasureEntry`, read tolerantly, written only when set.

## Tests
A file with `extended` metrics counts nothing, offers nothing in the measure editor and gives one line in "Was kommt an"; `app:hera:habit=journal`
ticks a linked item; all old fixtures give the same result.

## Report
Version and build, answer to question 4.
````
