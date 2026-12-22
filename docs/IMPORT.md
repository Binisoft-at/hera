# The Hera file

One CSV can carry a whole training plan, sleep program, audio guide, supplement plan, goals, experiments, measurements and lab
values. Any AI can write it: in Hera, **+ → Import → Prompt**, choose what you want, copy, paste the prompt into the other AI,
bring the answer back (paste it or open the file). Hera shows a preview first, says what she skipped and why, and one Undo
takes the whole import back. Importing the same file again updates it instead of doubling it.

```csv
# Hera file v1
type,key,title,text,say,kind,days,time,duration,count,group,rounds,breath
program,calm-nights,Ruhige Nächte,Zwei Wochen für einen ruhigeren Abend,,,,,,,,,
session,wind-down,Runterkommen,Vor dem Schlafen,Leg dich bequem hin.,breathing,daily,bed-45,,,,,
step,,Ruhig atmen,,Atme ein. Und langsam aus.,breathe,,,5m,,,,4-0-6-0
step,,Nachspüren,,Bleib noch einen Moment liegen.,rest,,,1m,,,,
habit,no-screen,Handy weglegen,,,,daily,bed-30,,,,,
```

- UTF-8, comma or semicolon, quotes around text with commas. Only the columns a file needs.
- `say` is what the voice speaks: the system voice, or ElevenLabs with your own key.
- `rule` rows let a plan adapt to the day ("if recovery < 34, then easier").
- Limits: 40 programs, 400 items per program, 120 steps per session, 100,000 rows.
- A `journal` row with the factor `dayMode` says which kind of day it was: `sick`, `travel` or `rest` for that day alone, `sick onwards`
  or `travel onwards` from that day until a row with `normal`. Hera writes it when you take your entries along.
- The full prompt lists the metric ids. It comes from the same tables as the importer (`HeraFileFormat.swift`), so they can't
  drift apart. This page is made from them too.

## Rows

| Row (`type`) | What it is |
|---|---|
| `program` | A plan over days or weeks. Its other rows follow below it. |
| `phase` | A part of the program with its own weeks. |
| `week` | What is special about a week: an easy week, a test week, a sentence to start with. |
| `session` | Something to do on a day: workout, breathing, audio guide, routine. Several rows may share a key when they are versions for different weeks. |
| `step` | One step of the session above, in order. Needs title, text or say. timer and rest need duration; count needs count; breathe needs breath and duration or count; measure needs metric. |
| `habit` | Something small to tick off. |
| `supplement` | Something to take, with the amount I gave you. |
| `target` | A number to reach per day or week. |
| `test` | A test or milestone on a day. With metric, compare and value Hera sees by itself when it is reached. |
| `card` | Something short to read on a day. |
| `reminder` | A notification, nothing to tick off. |
| `rule` | Adapts the day to a number. Checked once in the morning, in file order; the first rule that changes an item wins. |
| `factor` | A journal question I answer every day. |
| `goal` | One number to reach by a date. |
| `experiment` | A question I test on myself: one factor, one metric. |
| `measurement` | A value from the past. |
| `journal` | A journal answer or note from the past. |
| `lab` | One lab value, copied exactly from the report. |

## Columns

| Column | What to write |
|---|---|
| `type` | What the row is. Always filled. |
| `key` | Short stable id: lower-case letters, digits and dashes (easy-ride). Keep it when you change a file, so Hera updates instead of adding. |
| `program` | Key of the program the row belongs to. Empty = the last program row above. "none" = a session on its own. |
| `session` | Key of the session or test a step belongs to. Empty = the last session or test row above. |
| `title` | Short name shown in the app. For an experiment: the question. |
| `text` | What I read: summary, instruction, article. For a rule: the sentence I see when it applies. |
| `say` | What the voice says. On a session: the introduction. Markup see below. |
| `kind` | session: breathing, meditation, audio, routine, sauna, cold, reading, measurement, strength, functionalStrength, core, hiit, mixedCardio, stretching, yoga, pilates, mobility, walking, hiking, running, cycling, swimming, rowing, stairs, elliptical, crossCountrySkiing, downhillSkiing, tennis, racket, football, basketball, volleyball, climbing, dance, martialArts, golf, mindAndBody, other. step: instruction, timer, count, breathe, measure, question, check, rest, audio. week: normal, easy, test. factor: toggle, number, scale, time. experiment: before_after, alternate. |
| `phase` | Key of a phase: the row counts only in the weeks of that phase. |
| `week` | Program weeks: 3, 1-4 or 2/4/6. Empty = every week. |
| `days` | daily, mon;wed;fri, weekdays, weekend, every 3 days, day 1-7 (program days, 1 = first day), a date, or on demand (only when a rule adds it or I start it). Empty = daily; a card or test without days comes once, in its week. |
| `time` | 07:30, wake+30, bed-60 (minutes), after workout, after workout+15, morning, noon, afternoon, evening. Several times with ;. Empty = any time. For a factor: day or night. |
| `duration` | Length with unit: 45s, 10m, 1h 15m. |
| `count` | step: repetitions, or breaths. habit: times on that day. target: on how many days of the week it should be met. |
| `group` | Same letter on neighbouring steps = repeat them together. |
| `rounds` | How often the group is repeated, on its first step. A rest at the end of the last round is left out. |
| `breath` | Breathing pattern in-hold-out-hold in seconds: 4-0-6-0. 2+1-0-6-0 = a second small breath in. |
| `intensity` | rest, easy, moderate, hard, or zone1 to zone5. |
| `metric` | A metric id from the list below. |
| `compare` | >=, <=, >, <, = or between. |
| `value` | The number: target, goal, measured value or journal answer (yes, no, 2). With between: 7h-8h. Clock times: 23:00. For a scale factor: 1-5. experiment: what changes, yes (with it), no (without it), <= 1 or by 12:00. |
| `unit` | Only if it differs from the metric's unit in the list. For a number factor: its unit. |
| `per` | day (default) or week. week adds the days up, or averages them for scores and heart rates. |
| `from` | goal: the value today. |
| `date` | YYYY-MM-DD. goal: by when. measurement, journal, lab: the day. |
| `options` | Answers of a question step, separated by ;. Empty = free text. |
| `amount` | supplement: the amount exactly as I or my doctor gave it. Never invent one. |
| `if` | rule: the condition, for example recovery < 34 and sleepBank < -5. hrv avg7 < 40 = average of 7 days. mode = sick, travel or rest. |
| `then` | rule: what happens, see below. |
| `factor` | Key of the journal factor (experiment, journal). dayMode is the kind of day: value sick, travel or rest for one day, sick onwards or travel onwards until normal. |
| `baseline_days` | experiment: number of days as usual. |
| `test_days` | experiment: number of days with the change. |
| `length` | program: 8 weeks or 14 days. Empty = open end. |
| `start` | today, tomorrow, monday (the next one) or a date. |
| `goal` | program: what it is for, in one sentence. |
| `author` | program: who wrote it. |
| `language` | en or de: the language of say. |
| `voice` | female, male, system, or an ElevenLabs voice id. Empty = my default. |
| `style` | meditative, calm, neutral, motivational, prayerful, sleepy. |
| `sound` | Background: none, rain, ocean, wind, night, drone, bowls, brown_noise, pink_noise. |
| `bell` | start, end, every 5m, several with ;. |
| `link` | A web address you are sure exists, or george, maria, nina, serena, theo for my other apps (george logs strength training). |
| `optional` | yes = an offer that is not counted when I leave it out. |
| `note` | Source or remark. |
| `marker` | lab: name of the test as printed. |
| `qualifier` | lab: < or > if printed. |
| `ref_low` | lab: lower limit as printed. |
| `ref_high` | lab: upper limit as printed. |
| `ref_text` | lab: range or result in words. |
| `panel` | lab: section of the report. |
| `lab` | lab: name of the laboratory. |
| `fasting` | lab: yes or no. |
