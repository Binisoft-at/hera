# Hera – setup

The account steps for this app, from the Binisoft handbook's
[SETUP_CHECKLIST.md](https://github.com/Binisoft-at/binisoft-handbook/blob/main/SETUP_CHECKLIST.md)
with Hera's values. Claude turns it into a numbered claude.ai checklist and ticks steps off.

| | |
|---|---|
| App Store name | **Hera - Your Health Buddy** |
| Home-screen name | Hera |
| GitHub repo | `Binisoft-at/hera` (public, so CI is free) |
| Bundle ID (iOS + macOS) = SKU | `at.binisoft.hera` |
| Watch app | `at.binisoft.hera.watchkitapp` (ships inside the iOS app) |
| Widgets | `at.binisoft.hera.widgets` |
| Watch complications | `at.binisoft.hera.watchkitapp.widgets` |
| Own iCloud container | `iCloud.at.binisoft.hera` |
| Shared iCloud container / App Group | `iCloud.at.binisoft.shared` / `group.at.binisoft.shared` (exist – only tick them) |
| Shared keychain group | `$(AppIdentifierPrefix)at.binisoft.shared` (no portal step) |
| TestFlight group | `Binisoft Team`, automatic distribution |

All identifiers are defined in [`Config/Base.xcconfig`](../Config/Base.xcconfig).

## Steps (short form)

1. **GitHub** – public repo `Binisoft-at/hera`, attached to the session.
2. **Portal** – iCloud container `iCloud.at.binisoft.hera`; App IDs `at.binisoft.hera`
   (App Groups, iCloud with CloudKit, Push Notifications, HealthKit with background delivery; groups/containers configured),
   `at.binisoft.hera.watchkitapp` (App Groups, **HealthKit** with background delivery),
   `at.binisoft.hera.widgets` and `at.binisoft.hera.watchkitapp.widgets` (App Groups). After a capability has changed, the old
   provisioning profile of that App ID no longer fits and a new one has to be made.
3. **App Store Connect** – New App (iOS + macOS) "Hera - Your Health Buddy", bundle ID and SKU
   `at.binisoft.hera`; TestFlight → Internal Testing → `Binisoft Team`, automatic distribution.
4. **Repository secrets** – `APPLE_TEAM_ID`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`,
   `CLOUDKIT_MANAGEMENT_TOKEN`.
5. **CloudKit** – Actions → CloudKit schema → Run workflow; then CloudKit Console →
   `iCloud.at.binisoft.hera` → Development → Deploy Schema Changes → Deploy.
   First deployed on 22 December 2026. The template's `CD_Folder` and `CD_Item` are in Production too and have to stay in
   `cloudkit/schema.ckdb`, although Hera doesn't use them: CloudKit refuses an import that leaves out a deployed type.
6. **TestFlight** – a commit with `[testflight]` (or Actions → TestFlight → Run workflow).

## After a model change

`cloudkit/schema.ckdb` → CloudKit schema workflow → Deploy Schema Changes to Production → TestFlight.
New fields are optional or have a default; never rename or remove a synced field.

## Local development

```bash
make check                                             # no Mac needed
cp Config/Local.xcconfig.example Config/Local.xcconfig # set DEVELOPMENT_TEAM (Mac, signed runs)
make open
```

## Claude and ElevenLabs (optional, per person)

Hera works without either. The keys are typed into the app, never into a file, a chat or this repository.

- **Claude**: Claude Console → workspace "Hera" with a monthly limit → API key. In Hera: Einstellungen → Hera Buddy → Claude →
  "Schlüssel einfügen" → "Testen", then read what is sent and agree.
- **ElevenLabs**: API key with Text to Speech, Voices and User. In Hera: Einstellungen → Hera Buddy → Stimme.

Both keys sit in the iCloud Keychain and are shared with the other Binisoft apps.

## Other people

Texts for TestFlight and the App Store, the answers to Apple's questions and the owner's steps: [REVIEW.md](REVIEW.md). What Hera does with
data: [PRIVACY.md](../PRIVACY.md). Help: [SUPPORT.md](../SUPPORT.md). The app links to the last two on GitHub (`HeraLinks`), so they stay
where they are.

`CIRCLE_HOST` in `Config/Base.xcconfig` stays empty: then people hand their files over themselves and nothing goes to a server. Before
somebody sets it, `relay/` has to run, and PRIVACY.md, REVIEW.md and the App Privacy answers need the relay in them.
