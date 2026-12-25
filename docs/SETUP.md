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
   (App Groups, iCloud with CloudKit, Push Notifications, HealthKit with background delivery, for the relay also Associated Domains;
   groups/containers configured),
   `at.binisoft.hera.watchkitapp` (App Groups, **HealthKit** with background delivery),
   `at.binisoft.hera.widgets` and `at.binisoft.hera.watchkitapp.widgets` (App Groups). After a capability has changed, the old
   provisioning profile of that App ID no longer fits and a new one has to be made.
3. **App Store Connect** – New App (iOS + macOS) "Hera - Your Health Buddy", bundle ID and SKU
   `at.binisoft.hera`; TestFlight → Internal Testing → `Binisoft Team`, automatic distribution.
4. **Repository secrets** – `APPLE_TEAM_ID`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`,
   `CLOUDKIT_MANAGEMENT_TOKEN`, and `CLOUDFLARE_API_TOKEN` for the relay (below).
5. **CloudKit** – Actions → CloudKit schema → Run workflow; then CloudKit Console →
   `iCloud.at.binisoft.hera` → Development → Deploy Schema Changes → Deploy.
   First deployed on 22 December 2026. The template's `CD_Folder` and `CD_Item` are in Production too and have to stay in
   `cloudkit/schema.ckdb`, although Hera doesn't use them: CloudKit refuses an import that leaves out a deployed type.
6. **TestFlight** – a commit with `[testflight]` (or Actions → TestFlight → Run workflow).

## The relay

With it, numbers people share go out by themselves (`relay/`, [ARCHITECTURE](ARCHITECTURE.md)). Without it Hera works the same, only that
people hand files over. The order matters: signing fails when the entitlement in step 5 comes before the tick in step 4.

1. **Cloudflare**: a free account at `dash.cloudflare.com`. Profile icon → Settings → API credentials → API tokens → Create token →
   Start from scratch, for exactly this one account, with **Workers Scripts: Edit**, **D1: Edit** and **Account Settings: Read**. The token is
   only shown once.
2. **GitHub** → Settings → Secrets and variables → Actions → New repository secret → `CLOUDFLARE_API_TOKEN`. Never into a chat or a file.
3. **Actions → Relay → Run workflow** on `main`, with the tick "Put the relay online". It makes the address and the database in the EU
   (once), uploads, and sends a parcel there and back. A notice then names the address, `hera-relay.<name>.workers.dev`. If something is
   missing, it says what and puts nothing online. Only when it says "is uploaded but doesn't answer yet" everything is done, and the new
   address just isn't known everywhere: start it again after an hour.
4. **Portal** → Identifiers → `at.binisoft.hera` → tick **Associated Domains** → Save. Then Actions → App IDs, until it says
   `ASSOCIATED_DOMAINS on at.binisoft.hera: yes`.
5. **In one commit**: `CIRCLE_HOST` in `Config/Base.xcconfig` = the address from step 3 without `https://`, and in
   `Config/iOS/Hera.entitlements` the key `com.apple.developer.associated-domains` with the one entry `applinks:$(CIRCLE_HOST)`. With it an
   invitation opens Hera straight away. Without the tick leave the entitlement out: then a web page comes first, with a button to open Hera.
6. **Where to get Hera**: once there is a public TestFlight link, put it into the repository variable `RELAY_APP_LINK` (Settings → Secrets
   and variables → Actions → Variables) and run step 3 again. Only an upload brings it onto the page of an invitation.

Before a build with the relay goes to other people, the points marked in [REVIEW.md](REVIEW.md) have to be done. [PRIVACY.md](../PRIVACY.md)
describes the relay already, and the app links to the version on `main`, so it has to be there first.

Keep in mind:
- The free plan is enough. It takes 100,000 requests and 100,000 written rows a day. When they are used up, Hera shows the last state and
  goes on after midnight UTC. "Send as a file" works meanwhile. What to do when somebody floods it: [relay/README.md](../relay/README.md).
- PRIVACY.md promises 30 days at most. That counts on the 7 days for which Cloudflare can restore a database on the free plan. On the paid
  plan it is 30 days, so before a change of plan the promise has to change, there and in `CircleTexts.consent`.
- The address is in every build and every invitation. Leave `workers.dev` on, even if an address of our own comes along later.

## After a model change

`cloudkit/schema.ckdb` → CloudKit schema workflow → Deploy Schema Changes to Production → TestFlight.
New fields are optional or have a default; never rename or remove a synced field.

## Local development

```bash
make check                                             # no Mac needed
cp Config/Local.xcconfig.example Config/Local.xcconfig # set DEVELOPMENT_TEAM (Mac, signed runs)
make open
(cd relay && npm ci && npm test)                       # the relay, needs Node 22 and no account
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
