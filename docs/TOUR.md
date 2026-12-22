# The tour

Hera herself leads through the app on a practice page with a made-up person. Each step is something to do and ticks itself off
once it is done (`TourGuide.swift`; the steps are in `Packages/HeraCore/Sources/HeraCore/HeraTour.swift`).

- Opens once after install, then asks for Apple Health. After an update it shows only the new steps.
- Replay: Settings, or Help → Hera Tour on the Mac.

| Step | Teaches | Done when |
|---|---|---|
| welcome | what this is | tapped on |
| rings | Strain, Recovery, Sleep | a score is open |
| how | how each number is made | tapped on |
| day | swipe or calendar | the day changed |
| journal | answer a question | an answer is there |
| create | the + button | the sheet is open |
| import | let another AI write a plan | the import is open |
| programs | start a program | one runs |
| biology | biological age, lab reports | the page is open |
| buddy | ask Hera | the chat is open |
| presence | how much of Hera is on the screen (since version 2) | the settings are open |
| yours | favourites and arrangement | a favourite changed |
| wrist | watch and widgets | tapped on |
| finish | where to replay | tapped on |

New feature: add a step with `since: version + 1`, raise `version`, run the tests.
