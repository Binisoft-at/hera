# What the other Binisoft apps can tell Hera

Hera works without any of this. Every order makes one part of her numbers better. The apps talk through small day files in
the shared iCloud folder (exchange format v1, the same Thalia reads); nobody opens another app's database.

How to use it: open a Claude session for the app, paste the block, done. Start with **George and Nina**, they help most.

| App | What Hera reads today | What the order adds | What it improves |
|---|---|---|---|
| George | finished workouts, cardio | effort, hard sets, load per muscle | Strain, muscular load, muscle freshness |
| Nina | calories, protein, water, supplements | caffeine and alcohol with time, last meal, targets | Sleep and Energy, Nutrition, patterns |
| Maria | meditations done | minutes, how it felt before and after, shared voice key | Stress, mindfulness, spoken guides |
| Theo | tasks and focus blocks done | what is planned and overdue | mental load in Stress |
| Finn | spending by category | the day's total, also when it is zero | patterns only, never a score |
| Serena | her sleep score, sleep, need and debt from a file on the device ([ARCHITECTURE](ARCHITECTURE.md)), her diary | details per night | one sleep score for both apps |
| Thalia | goals | knows Hera as a source | goals can follow Hera's numbers |

## George

````markdown
# Order: George tells Hera how hard a workout was (Binisoft exchange, format v1)

Hera is Binisoft's new health app. It reads the same day files George already writes for Thalia. It needs effort, sets and
muscle load per workout, because workouts recorded on the watch carry none of that in Apple Health. The format stays v1.
Thalia ignores the new metrics. Work by the handbook: short plan in docs/THALIA.md, logic in GeorgeCore with tests, version
up, TestFlight, short report. If something is unclear: ask, don't guess.

## 1. Format file
Replace `ExchangeFormat.swift` with Thalia's copy, verbatim:
https://github.com/Binisoft-at/thalia/blob/main/Packages/ThaliaCore/Sources/ThaliaCore/ExchangeFormat.swift
The new metric names are plain strings in `ThaliaExport`, not entries in the table.

## 2. Minutes on the existing facts
`workout.done` and `cardio.done` get `value` = active whole minutes of that part and `unit` = "min". Everything else stays.
Leave both out when the minutes are 0.

## 3. New facts per finished workout (`kind` "value", `origin` "app", `at` = end of the workout)
| metric | value | leave out when |
|---|---|---|
| `session_effort` | the owner's rating 1-10 | not rated |
| `energy_before` | the answer 1-5 | not asked |
| `hard_sets` | hard sets (`countsOnce`), warm-ups not counted | 0 |
| `volume_kg` | whole kg | 0 |
| `muscle_load` | hard-set equivalents of one muscle, 2 decimals, exactly what `MuscleEngine.events` gives; one fact per muscle | 0 |

- `id` = `<metric>-<workout UUID>`; for muscles `<metric>-<workout UUID>-<muscle>`. Hera joins on that UUID.
- `ref` = the workout's usual ref (template UUID, `frei-tennis` ...); for muscles `muscle-<raw value>` (`muscle-upperBack`).
- `refTitle` German. At most 19 muscle facts per workout.

```json
{"v":1,"source":"george","day":"2026-11-22","generatedAt":"2026-11-22T19:02:00+01:00","facts":[
 {"id":"hard_sets-3B0C5C0E-0000-4000-8000-000000000001","kind":"value","metric":"hard_sets","value":18,"ref":"7A11D2F4-0000-4000-8000-000000000002","refTitle":"Oberkörper A","title":"Harte Sätze","at":"2026-11-22T18:58:00+01:00","origin":"app"},
 {"id":"muscle_load-3B0C5C0E-0000-4000-8000-000000000001-chest","kind":"value","metric":"muscle_load","value":6.56,"ref":"muscle-chest","refTitle":"Brust","title":"Muskellast · Brust","at":"2026-11-22T18:58:00+01:00","origin":"app"},
 {"id":"session_effort-3B0C5C0E-0000-4000-8000-000000000001","kind":"value","metric":"session_effort","value":7,"ref":"7A11D2F4-0000-4000-8000-000000000002","refTitle":"Oberkörper A","title":"Anstrengung","at":"2026-11-22T18:58:00+01:00","origin":"app"},
 {"id":"wo-3B0C5C0E-0000-4000-8000-000000000001","kind":"workout.done","ref":"7A11D2F4-0000-4000-8000-000000000002","refTitle":"Oberkörper A","title":"Oberkörper A","value":52,"unit":"min","at":"2026-11-22T18:58:00+01:00","origin":"app"}]}
```

## 4. Tests
Ids stable across two runs; a workout without rating has no `session_effort`; the sum of `muscle_load` per muscle equals
`MuscleEngine`; `training_min` and all old ids, refs and days unchanged; Thalia's reader accepts the file with no skipped fact;
a day with three workouts stays far under 256 KB.

## Rules
Only workouts recorded in George. **Nothing from Apple Health**: no heart rate, no calories, no loads of tennis or runs that came
from Health. Effort only if the owner rated it in George. The switch "An Thalia liefern" covers this too. No CloudKit schema
change. Never on the watch, never from demo or in-memory stores. Public repo: neutral examples.

## Report
Version and build, which metrics are delivered, a sample day file with made-up numbers.
````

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

---
