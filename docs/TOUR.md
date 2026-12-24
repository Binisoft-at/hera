# The tour

Hera herself leads through the app on a practice page with a made-up person. Each step is something to do and ticks itself off
once it is done (`TourGuide.swift`; the steps are in `Packages/HeraCore/Sources/HeraCore/HeraTour.swift`).

- After install the Welcome comes first: who Hera is, Apple Health, the profile. Its last page offers the tour. Whoever sets things up later
  gets it at the next start. After an update it shows only the new steps, between `whats-new` and `finish`.
- Replay: Settings, or Help → Hera Tour on the Mac.
- On the Mac the practice page is a sheet, and there the buttons next to the title don't show. "+" and the gear stand on Home instead
  (`TourButtons`), and no step may ask for another button of the bar.

| Step | Teaches | Done when |
|---|---|---|
| welcome | what this is | tapped on |
| rings | Strain, Recovery, Sleep | a score is open |
| how | how each number is made | tapped on |
| health | the Health Score: Body, Mind, Soul and the next steps (since 4) | its page is open |
| graph | the day as a line, read with the finger (since 4) | tapped on |
| day | swipe or calendar | the day changed |
| journal | answer a question | an answer is there |
| create | the + button | the sheet is open |
| import | let another AI write a plan | the import is open |
| programs | start a program | one runs |
| biology | biological age, lab reports | the page is open |
| buddy | ask Hera | the chat is open |
| chats | all chats, a new one, where they are kept (since 4) | tapped on |
| presence | how much of Hera is on the screen (since 2) | the settings are open |
| morning | the message about the night (since 3) | tapped on |
| sign | the sign in the bar while something goes on (since 4) | tapped on |
| yours | favourites and arrangement | a favourite changed |
| circle | sharing with people you trust (since 4) | tapped on |
| wrist | watch and widgets | tapped on |
| watch-night | the watch works out the night itself (since 4) | tapped on |
| finish | where to replay | tapped on |

`health` stands before `day`, because Home shows the Health Score only today. New feature: add a step with `since: version + 1`, raise
`version`, run the tests (`HeraTourTests` lists what people who know Hera get to see).
