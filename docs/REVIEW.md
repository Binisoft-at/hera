# Hera for other people: TestFlight and App Store

Texts to copy into App Store Connect, the answers to Apple's questions, and what only the owner can do. The public pages are
[PRIVACY.md](../PRIVACY.md) and [SUPPORT.md](../SUPPORT.md). When one of them changes, check this page too.

## Open points

Nobody can fill these in but the owner. Until then they stay out of the public texts.

**Needed before a build with the relay (`CIRCLE_HOST`) goes to other people**, because Binisoft then keeps data of theirs itself, even though
it can't read it:

- [ ] **OPEN: contact address.** The GDPR expects a name and a contact in the privacy policy. PRIVACY.md and SUPPORT.md only say "Binisoft"
      and lead to GitHub for now. App Store Connect needs a feedback e-mail for testers too.
- [ ] **OPEN: who is responsible in law** (name or company as registered, address). It belongs in PRIVACY.md under "Who makes Hera" and
      "Wer Hera macht".
- [ ] **OPEN: Cloudflare as processor.** PRIVACY.md says that Cloudflare runs the relay for Binisoft as a processor. Check in the Cloudflare
      account that its data processing terms are part of the contract, also for passing data on to the USA, and keep a copy. Note the relay in
      Binisoft's own list of processing (Art. 28 and 30 GDPR).

**Needed for the App Store:**

- [ ] `TEST_NOTES = NO` in `Config/Base.xcconfig`. It takes away the button for test notes. The paragraphs about it in PRIVACY.md go too.

**Needed for TestFlight or the App Store in any case:**

- [ ] **OPEN: contact for Apple's reviewer**: first name, last name, phone, e-mail. Only typed into App Store Connect, never written here.
- [ ] **OPEN: trader or not** under the EU's Digital Services Act. For the App Store only. A trader's address, phone and e-mail become public.
- [ ] **OPEN: check of the privacy policy** by somebody who knows the law, before the App Store. It describes what the code does. It is no
      legal advice. The part about the relay (consent for health data, legal basis, Cloudflare) is better read before other people use it.

## Test information (TestFlight)

**Beta description, English**

> Hera explains your day from Apple Health: Strain, Recovery and Sleep, each with its parts. Your own devices work out every number, not a
> server. No account. Hera is no medical device.

**Beta description, German**

> Hera erklärt dir deinen Tag aus Apple Health: Belastung, Erholung und Schlaf, jeweils mit den Teilen dahinter. Deine eigenen Geräte
> rechnen jede Zahl selbst aus, kein Server. Kein Konto nötig. Hera ist kein Medizinprodukt.

**What to test, English**

> The first start. A night with and without a watch: open Sleep, then "Enter the night". A week of journal. Texts that sound wrong or odd.
> Please don't send health values or screenshots that show your own numbers.

**What to test, German**

> Der erste Start. Eine Nacht mit und ohne Uhr: Öffne Schlaf, dann „Nacht eintragen“. Eine Woche Journal. Texte, die falsch oder komisch
> klingen. Schick bitte keine Gesundheitswerte und keine Bildschirmfotos mit deinen eigenen Zahlen.

**Privacy policy**: `https://github.com/Binisoft-at/hera/blob/main/PRIVACY.md` ·
**Support**: `https://github.com/Binisoft-at/hera/blob/main/SUPPORT.md` · **Sign-in required**: off

## Notes for the reviewer

> No login exists and none is needed: there are no accounts, and no server works out a score. Hera reads Apple Health on the device and
> calculates there.
>
> To see the app with data: Settings > Replay the tour. It opens the full app with a made-up person.
>
> To test without a watch: Sleep > Enter the night.
>
> The buddy answers on the device. The optional connections to Claude (Anthropic) and ElevenLabs need the user's own key, show what is sent
> and ask for consent first (5.1.2(i)). Without them everything else works.
>
> Nothing read from HealthKit is stored in iCloud (5.1.3(ii)). CloudKit only holds what the user types into the journal, programs and goals,
> in the user's private database.
>
> People can show each other values they pick, one person at a time (Settings > Share with others). Off by default, from 16, explicit consent
> first. The device encrypts the values for that one person and sends them through our relay, a small server that keeps only the newest
> encrypted parcel, for 30 days at most, and can't open it. Nothing of it goes into iCloud, to advertisers or to anybody else. There is no
> public content and no chat, only a wave once a day, and either side can end it at any time. To try it: two devices, or the tour, which has
> made-up people.
>
> The watch app can read the night from HealthKit itself, if the user allows it there. It writes nothing.
>
> Hera compares people with their own usual values. She names no disease, gives no dose, and says that she doesn't replace a doctor (1.4.1).
> Methods and sources are in the app under "What the numbers mean" and in docs/ALGORITHMS.md.

## Answers to Apple's questions

- **Regulated medical device: No.** Intended purpose: general wellness and self-observation (Regulation (EU) 2017/745, recital 19; MDCG
  2019-11 rev. 1). This only holds while no text diagnoses, predicts or treats. Never advertise with "detects", "diagnoses", "early
  warning" or "medical".
- **Age rating**: medical or wellness topics yes, infrequent and informational. Alcohol and tobacco: infrequent references (journal and
  questionnaire). No content by users that others can see, except what somebody shows to a person they invited. No unrestricted web access, no
  gambling, no ads.
- **Export compliance**: `ITSAppUsesNonExemptEncryption` is `false` in the Info.plist. Hera only uses the encryption of Apple's system (TLS,
  CryptoKit).
- **App Privacy** (App Store only), the careful answer: **Health**, **Fitness** and **Other User Content**, each with purpose App
  Functionality, linked to the person, no tracking. Two things lead to it. Facts about health can go to Anthropic when somebody connects their
  own key. And chosen values lie on Binisoft's relay for up to 30 days when somebody shares, among them workouts, steps and Strain
  (**Fitness**), the name they typed and the titles of goals they picked (**Other User Content**). By Apple's
  [definition](https://developer.apple.com/app-store/app-privacy-details/) data is collected when it is stored in a readable form. Binisoft
  can't read the parcels, so naming them is more than Apple asks for. `App/Resources/PrivacyInfo.xcprivacy` says the same. Change both
  together.
- **Needed**: iPhone or iPad with iOS 26. Apple Watch with watchOS 26 and Mac with macOS 26 are optional.
- **Pictures** only come from the demo (`-Demo`). Never real values, names or screenshots of a real person.

## Steps for the owner

Nothing here happens by itself.

1. App Store Connect → Apps → Hera → App Information: enter the **privacy policy URL** from above.
2. App Information → **Age Rating**: the answers above.
3. App Information → App Compliance → **Regulated Medical Device: No**. Only the Account Holder or an Admin can do this.
4. TestFlight → **Test Information**: description, feedback e-mail, contact for the reviewer, notes for the reviewer, "Sign-in required" off.
   With the relay: first the points at the top of this page.
5. TestFlight → **External Testing** → + → a group, for example "Hera Testers". The internal group `Binisoft Team` stays as it is.
6. In the group: Builds → + → newest build → Submit. The first build of a version gets a full **Beta App Review**, usually a day or two.
   Later ones often don't. External groups take each build by hand.
7. After the approval: Testers → **Create Public Link**, first with a limit of 50, or invite by e-mail. A build ends after 90 days, so a new
   one is needed at least every three months.
8. Tell the testers: an iPhone with iOS 26, install TestFlight, open the link. Every person needs their own device with their own Apple
   Account.
9. Optional: GitHub → Settings → Pages, for a nicer address than the one on GitHub.
10. Later, for the App Store: screenshots, App Privacy, category Health & Fitness, trader status, price.
