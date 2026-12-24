# How Hera looks

"Calm clarity, personal company." Hera belongs to the Unison family of the Binisoft apps. This page says which of its rules hold in this app
and where they live in the code. Everything here is the first version, made from the owner's design system 1.0.

## What stays

- The first thing on Home is **strain, recovery and sleep**. Nothing stands above them except something that needs an answer.
- The tabs stay **Start, Journal, Fitness, Biology**, with "+" in the middle. The design system suggests other names; the way through the app
  is settled and people find everything within it.
- Numbers, units, period and source always come before Hera. She never covers them and never gives them a colour.

## Colours

`Shared/Design/HeraTheme.swift`, `Palette`. Roles, not colour names:

| Role | Light | Dark | For |
|---|---|---|---|
| background | F8F7F4 | 111727 | the page |
| card | FFFFFF | 1B2438 | cards |
| raised | EFEEE9 | 25314A | chips, fields, tiles inside a card |
| subtle | F0ECEF | 25314A | behind something that belongs to Hera |
| text / body / label | 17213B / 3C4863 / 526078 | F5F7FC / D2DAE9 / B8C2D6 | text, from strong to quiet |
| accent, onAccent | A52B50, FFFFFF | FF9CB4, 17213B | what can be tapped, and the words on a filled button |
| better, worse, info, danger | 17653F, 825500, 2459AE, AD2636 | 8DDAB0, F1CD79, A8C8FF, FFABB4 | state, always with a word or a symbol |
| betterFill, worseFill | 17917A, C97C12 | 2BA88B, CC8228 | bars, rings and lines with two directions, never text |
| brand | CF426F | CF426F | the app icon and large areas without text |

Every text colour reaches 4.5 : 1 on all three surfaces. The scores keep their own colours (`ScoreKind.ink`, `.gradient`), checked on the same
surfaces. The coral of Hera's body is only in the pictures of her.

## Room and shape

`Space`: 8, 12, 16 inside a card, 20 from the edge of the screen to the cards (`page`), 32 between groups. Cards have corners of 24, small
areas and buttons 16. No card in a card in a card. Glass only for what floats: the "Ask Hera" bar, the tab bar, the little messages.

Buttons: `.buttonStyle(.heraMain)` for the one main button of a page and `.buttonStyle(.hera)` for the others. A soft area in the colour of the
words on it is `softTint`: 12 % on the colour of a card, whatever lies behind, because that is where every tint can still be read.

Text uses the system font and grows with the person's setting. Numbers have equal digits (`monospacedDigit`). Nothing that can be tapped is
smaller than 44 points. With very large text a value stands below its name (`rowLayout`), because side by side long words break in the
middle. What somebody types has the colour of all other text; without one the system writes it in black.

## Charts

`Shared/Design/ChartStyle.swift` and `RibbonCanvas.swift`, `App/Sources/UI/Charts`. A day is a ribbon (`DayRibbon`), weeks and months are a
`TrendChart`.

- The line is cut where something begins or ends. Every phase is a stroke of its own, with its symbol in the lane above. Never words there.
- A phase has one colour everywhere: sleep indigo, movement red-orange, calm green, tense teal. Everything else has the colour of the topic.
- What charges glows, what drains doesn't. What is known is solid, what is guessed is dotted, and the dot with a halo is now.
- A number that still moves today is only a dot. The line ends the day before, so it doesn't fall every morning.
- A word or number between the lines stands on `chartWord()`, so no line strikes it through.
- The finger reads in a bubble above the chart, never under the finger, and nothing jumps. On the Mac the pointer does the same.
- Text never has the colour of the data, and a colour is never the only sign. VoiceOver gets the facts in full words and the audio graph.

## Short labels

One small number needs a sign, not a sentence. Building blocks: `StatSign` and `Stat` in Core, and `StatMark`, `StatStrip`, `DeltaLabel`,
`UsualNote` and `ShortText` for the pages.

- "Ø" only for real averages. The parts of the Health Score are points made from an average, so they have no sign. What is usual for a person is a median and has its own sign, the little green bar, like the band in a chart.
- "≈" means estimated, or that it may still move, for example while the night isn't surely over. "±" is "varies by". Arrows are more and less,
  for clock times later and earlier. "=" is as usual. A number next to an arrow has no plus or minus: "↑ 4 ms"
  (`HeraFormat.withoutSign`), but VoiceOver hears it.
- Ranges have an en dash: "48–69 ms". With spaces when one end has a sign, a unit or a word of its own: "7h 25m – 8h 40m".
- "3/5" for a number of a number, "1.820 / 2.400 kcal" for amounts, with the unit once. Clock times without "um". "7 T" only next to a sign.
- Words for a state (Normal, Higher, Excellent) stay words. Sentences, reasons, buttons, empty pages, messages and Hera's answers stay long.
- VoiceOver always hears the whole word: `Stat.spoken`, or `ShortText`.
- **A new sign needs an entry in `SignGuide`.** A test fails without one.

## What goes on in the background

Only the sign in the bar says it (`WorkSignItem`), at the top left, on the Mac in the bar of the window. Never a card, a banner or a line on a
page, and nothing moves because of it.

- It comes after 0.6 seconds of work, so most updates pass unseen. A problem or news is there at once.
- One sign for everything (`HeraWork.current`): a locked iPhone first, then what is running, then a problem, then
  news, and last the search for patterns. A ring when the end is known, else the wheel.
- Tapping it says in one or two sentences what goes on and what helps. News is gone once it was read.
- Pulling a page down lets go after 0.4 seconds; the sign takes over.

## Hera

A soft coral heart with two equal lobes, two small dark eyes, a small closed smile, a warm band from the lower left to the upper right, a small
glowing heart below the face, two hands and two short feet. She is never mirrored and never gets a nose, teeth, a cross or a heartbeat line.

All pictures come from one 3D model in `design/buddy` (see its README), so every pose shows the same Hera. In the app: `BuddyFigure` (body and
face up to 64 points, the whole figure above) and `BuddyCard`.

| Pose | When | Never |
|---|---|---|
| idle | most of the time | |
| listening | a field opens, the person starts to write | |
| thinking | only while a real request runs | as decoration |
| explaining | she explains something next to her | with a hand over numbers |
| encouraging | an optional next step | again and again |
| celebrating | once, below a second, after something was really saved or finished | because of a health value |
| resting | evening, night, a quiet session | |
| uncertain | something is missing or contradicts itself; the text says what | |
| supportive | a sensitive topic, a value outside the range, an error | together with a cheerful text |

- **One figure per page.** Where she has a card, no second one stands in the header, in the bar or in another card.
- `buddySurface()` is the quiet area behind her. While one is on the screen, her little message brings a symbol instead of her face.
- **Her card on Home can be put away for today.** Then it comes back when she can say something about the person's own numbers again, or by
  hand in "Arrange Home".
- **A model is no source.** Its answers are marked "Buddy-Einordnung"; behind every answer stands who wrote it and which values it rests on.
- **She stands still.** A new pose fades over and she nods once. No breathing, no blinking, no heartbeat. With Reduce Motion she only changes.
- **How much of her** (`BuddyPresence`, in the buddy settings): visible, small (the standard) or quiet. Quiet takes away the figure and every
  remark nobody asked for. "Ask Hera" and everything needed to use the app stays.
- She comes up by herself at most once while the app is open, never while the person types, and never twice about the same thing.
- While the person types, she is small or not there. With very large text she stands above the words.
- VoiceOver skips her. Whatever she shows is also written there.

## App icon

`design/icon-1024.png` is the owner's approved picture. iPhone, iPad and the App Store get exactly this file. `python design/icon.py` makes the
icons of the Mac (rounded, with room around it) and the Watch (more ground around her, so the circle doesn't touch her hands). Nobody draws,
sharpens or recolours her. There is no version of our own for the dark and the tinted Home Screen; iOS makes those from the same picture.

## How she talks

Warm, grown-up, concrete, short. German with "du". One sentence says what the numbers show, a second one may offer help.

- She is an assistant, not a human being, and never says otherwise.
- No guilt, no shame, no hurry, no "I missed you", no streaks that can be lost, no praise for a body, a meal or a value.
- A missing number is missing. It is neither zero nor a good sign, and never a story about motivation.
- Two things after each other are not cause and effect.
- "Saved" is only said after it was saved.
- No diagnosis, no change of medicine, no promise.
- **A score describes how things stand, never the person:** no grade, no red, no ranking among people.

## Watch, complications, widgets and Mac

- The watch is always black. Rows of a list stand on `card`, numbers and words on the black itself.
- A face shows today's numbers, or the last ones it knows: paler, without yesterday's words and targets, and with "Stand: gestern, 21:40"
  (`HeraSnapshot.lastResult`, `age`). Energy and stress are about this very moment, so nothing of them is left the next day. A ring without
  room for the day shows a dash.
- Where there is nothing, it says "Hera öffnen" and what then appears. Only there a widget may show Hera, as a still picture; a
  complication never does.
- On the watch she is only on a page with nothing else on it, and at the end of a breathing exercise. How much of her the person wants
  travels with the snapshot.
- The rows of a form are nearly as grey as `raised` on the Mac. A filled shape in them takes `raisedInRow`.
- On the Mac the title and the edges of a sheet have the colour of the page (`sheetTitleColour`, `sheetEdgeColour`).
  Only the strip with the buttons at the bottom keeps the grey of the system. The main window needs
  nothing for that: a page's own background reaches up behind the title. A colour for the window itself would put white there.
- The chosen row of the Mac's sidebar and menus takes the colour `AccentColor`, not `.tint`, and the system writes on it in white. That is
  why this colour has a darker shade of its own for the dark look of the Mac (CF426F). Rows there get no text colour.

## Before a change is done

Light and dark, large text, Reduce Motion, "Quiet", an empty page, a page with missing numbers, VoiceOver, iPhone, iPad, Mac and Watch.
