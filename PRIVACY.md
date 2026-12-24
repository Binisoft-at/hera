# Privacy

[Deutsch](#datenschutz)

This page is about **Hera – Your Health Buddy** for iPhone, iPad, Mac and Apple Watch.

**In short:** Your own devices work out every number, not a server. Hera has no accounts, no ads, no analytics and no tracking. Binisoft
never receives your health data. Something leaves your devices only if you switch it on.

## Who makes Hera

Binisoft. Questions about privacy: see [SUPPORT.md](SUPPORT.md). For something that shouldn't be public, use **Security → Report a
vulnerability** in this repository; only Binisoft can read that.

## What Hera reads, and why

If you allow it, Hera reads from Apple Health: heart, sleep, signals at night such as breathing and wrist temperature, movement, workouts
(without your routes on the map), food and drinks, body, glucose, mindfulness, mood and daylight, and your date of birth, sex and wheelchair
use. She uses this for one thing: to show you your day, your scores and your Biological Age. You choose for each kind, and you can change it
at any time in the iPhone's settings under Privacy & Security → Health → Hera.

Hera writes only two things to Apple Health: mindful minutes and moods you log in Hera. She never writes her own scores there.

## What stays on your device

Everything from Apple Health, all scores, lab values, measurements, your profile with name and photo, the questionnaire, nights you enter
yourself and the chats with Hera Buddy stay in a database on your device. It is **not in iCloud** and **not in the device's backup**. Lab
reports are read on the device, and the picture isn't uploaded.

Your iPhone passes results on to your Apple Watch and to Hera's widgets, directly and not through iCloud. If you allow Apple Health on the
watch as well, the watch reads your night there and works it out itself. For that it gets your last weeks from the iPhone. What it reads and
works out stays on the watch and on your iPhone, and the watch writes nothing to Apple Health.

Your device makes the message about your night itself. Its numbers can stand on your lock screen until you hide or switch off notifications.

## What syncs through your own iCloud

What you enter in the journal (answers, notes and how you feel), programs, goals and how you arranged Hera sync through your private iCloud,
so that your devices show the same. Only your Apple Account can read it. Binisoft can't.

## Other apps by Binisoft

Binisoft's apps share a folder on your device, not in iCloud. What Hera's widgets show lies there: today's scores and your plan. If you also
use other Binisoft apps, Hera reads the files they leave there, for example your sleep from Serena. For George and Nina she leaves her day
scores of the last two weeks. You switch that off in Hera, and what the others leave in those apps. If you have none of them, only Hera
reads the folder.

## What leaves your devices only if you switch it on

- **Claude.** If you enter your own key and agree, Hera sends your question and the facts it needs to Anthropic, a company in the USA. That
  can include scores, heart rate, sleep, workouts, journal entries and lab values. When you go on in a chat, the last questions Claude
  answered there are sent again with the answers. What Hera answered on your device stays there. If Claude needs more for the answer, it can
  ask Hera for it, for example for a month of one value. When you import a lab report, Claude also gets the names of tests Hera doesn't
  know, with unit, range and heading, but not the results. Hera doesn't add your name, date of birth or location. What you type is sent too.
  Your own name, e-mail addresses, phone and insurance numbers and IBANs are cut out of it as far as Hera recognises them. You see what is
  sent before you agree, and you can keep health values out of it. Anthropic's own terms apply there: [Anthropic's privacy
  policy](https://www.anthropic.com/legal/privacy).
- **ElevenLabs.** If you enter your own key and use one of their voices, the spoken text of a session goes to ElevenLabs. Hera adds no
  health values. A session you wrote yourself is sent the way you wrote it. ElevenLabs' own privacy policy applies there.
- **Your Mac.** If you switch it on, the iPhone sends its results to your Mac, encrypted and over your own Wi-Fi, not over the internet.
- **Sharing with people you invite.** Off until you use it. For each person you choose what they see: Health Score, Body, Mind, Soul,
  Recovery, Sleep, Strain, Stress, Energy, Nutrition, last night's sleep, workouts, steps, resting heart rate and HRV, Biological Age, name,
  progress and target date of goals you pick; and how many days back. The name you type for them goes along, chats, notes, journal answers and lab
  values never do. Your device encrypts the file so that only that person's Hera can read it (X25519, ChaCha20-Poly1305). You hand it over
  yourself, for example with AirDrop or a messenger. It doesn't pass through a server of Binisoft. An invitation has only that name and a
  key in it, no numbers, and is good for three days. You can pause or remove somebody at any time. After 30 days without a new file their
  Hera no longer shows your numbers, and deletes them when she is next opened. What somebody has already seen, nobody can take back.

Your keys for Claude and ElevenLabs are in your iCloud Keychain. Other Binisoft apps on your devices can use them too, and each key only
goes to the service it belongs to. If you share with somebody, the names of both of you, what you chose for them and the keys for it are in
your iCloud Keychain too, so that your other devices know them. There are no health values in it.

What you export or share yourself goes where you send it.

## What Binisoft receives

No health data and no entries. Hera has no analytics and sends no reports by herself. The log in Hera stays on your device until you copy
it. It contains no health values.

Some things come from Apple: crash reports, if you share them with app developers in the iPhone's settings. While you test Hera through
TestFlight, Apple also gives Binisoft crash reports, how often you opened the test version and on which device, the feedback you send, and
your name and e-mail address if you were invited by e-mail.

## Stopping, exporting, deleting

- **Stop:** Take back the permission in the iPhone's settings under Privacy & Security → Health → Hera. Switch off Claude, ElevenLabs, the
  Mac or sharing in Hera.
- **Export:** Settings → Export. You get files you can open anywhere.
- **Delete:** Settings → Delete removes the health data on this device, or everything, including your entries in iCloud. You delete chats
  one by one or all at once; deleting the health data leaves them. A chat in the trash is gone after 30 days. Deleting everything also ends
  sharing. Apple Health itself stays as it is. If you only delete the app, its database on the device goes with it, but your entries in
  iCloud stay. So use Settings → Delete first.

What was already sent to Anthropic or ElevenLabs you delete there.

## Your rights

Under the GDPR you have the right to see, correct, take with you and delete your data, to withdraw consent and to object to its use. Your
data is with you, so you can do all of this in Hera yourself. If you think something is wrong, you can complain to a data protection
authority, for example the one in your country.

## Children

Hera isn't meant for people under 16.

## Changes

When something changes here, the date below changes too. Every earlier version stays visible in the history of this file.

Last changed: 24 December 2026

---

# Datenschutz

[English](#privacy)

Diese Seite gilt für **Hera – Your Health Buddy** auf iPhone, iPad, Mac und Apple Watch.

**Kurz gesagt:** Deine eigenen Geräte rechnen jede Zahl selbst aus, kein Server. Hera hat keine Konten, keine Werbung, keine Analyse und
kein Tracking. Binisoft bekommt deine Gesundheitsdaten nie. Etwas verlässt deine Geräte nur, wenn du es einschaltest.

## Wer Hera macht

Binisoft. Fragen zum Datenschutz: siehe [SUPPORT.md](SUPPORT.md). Für etwas, das nicht öffentlich sein soll, nimm in diesem Repository
**Security → Report a vulnerability**. Das kann nur Binisoft lesen.

## Was Hera liest und warum

Wenn du es erlaubst, liest Hera aus Apple Health: Herz, Schlaf, Signale in der Nacht wie Atmung und Handgelenktemperatur, Bewegung,
Trainings (ohne deine Strecken auf der Karte), Essen und Trinken, Körper, Glukose, Achtsamkeit, Stimmung und Tageslicht, dazu Geburtsdatum,
Geschlecht und Rollstuhlnutzung. Sie braucht das nur für eines: um dir deinen Tag, deine Scores und dein biologisches Alter zu zeigen. Du
entscheidest für jede Art einzeln. Ändern kannst du es jederzeit in den Einstellungen des iPhones unter Datenschutz & Sicherheit → Health →
Hera.

In Apple Health schreibt Hera nur zwei Dinge: achtsame Minuten und Stimmungen, die du in Hera einträgst. Eigene Scores schreibt sie dort nie
hinein.

## Was auf deinem Gerät bleibt

Alles aus Apple Health, alle Scores, Laborwerte, Messwerte, dein Profil mit Name und Foto, der Fragebogen, Nächte, die du selbst einträgst,
und die Chats mit Hera Buddy bleiben in einer Datenbank auf deinem Gerät. Sie ist **nicht in iCloud** und **nicht im Backup** des Geräts.
Laborbefunde liest das Gerät selbst, und das Bild wird nicht hochgeladen.

Dein iPhone gibt Ergebnisse an deine Apple Watch und an Heras Widgets weiter, direkt und nicht über iCloud. Erlaubst du Apple Health auch
auf der Uhr, liest sie dort deine Nacht und rechnet sie selbst aus. Dafür bekommt sie vom iPhone deine letzten Wochen. Was sie liest und
ausrechnet, bleibt auf der Uhr und auf deinem iPhone, und in Apple Health schreibt die Uhr nichts.

Die Mitteilung zu deiner Nacht macht dein Gerät selbst. Ihre Zahlen können auf dem Sperrbildschirm stehen, bis du Mitteilungen verbirgst
oder ausschaltest.

## Was über deine eigene iCloud läuft

Was du ins Journal einträgst (Antworten, Notizen und wie es dir geht), Programme, Ziele und deine Anordnung synchronisieren über deine
private iCloud, damit alle deine Geräte dasselbe zeigen. Lesen kann das nur dein Apple Account. Binisoft kann es nicht.

## Andere Apps von Binisoft

Die Apps von Binisoft teilen sich einen Ordner auf deinem Gerät, nicht in iCloud. Dort liegt, was Heras Widgets zeigen: deine Scores von
heute und dein Plan. Nutzt du auch andere Apps von Binisoft, liest Hera die Dateien, die sie dort ablegen, zum Beispiel deinen Schlaf von
Serena. Für George und Nina legt sie ihre Tageswerte der letzten zwei Wochen dazu. Das schaltest du in Hera aus, und was die anderen
ablegen, in der jeweiligen App. Hast du keine davon, liest nur Hera den Ordner.

## Was deine Geräte nur verlässt, wenn du es einschaltest

- **Claude.** Trägst du einen eigenen Schlüssel ein und stimmst zu, schickt Hera deine Frage und die nötigen Fakten an Anthropic, eine Firma
  in den USA. Das können Scores, Puls, Schlaf, Trainings, Einträge im Journal und Laborwerte sein. Fragst du in einem Chat weiter, gehen die
  letzten Fragen, die Claude dort beantwortet hat, mit den Antworten noch einmal mit. Was Hera auf deinem Gerät beantwortet hat, bleibt
  dort. Braucht Claude für die Antwort mehr, kann es Hera danach fragen, zum Beispiel nach einem Monat eines Werts. Liest du einen Befund
  ein, bekommt Claude auch die Namen von Tests, die Hera nicht kennt, mit Einheit, Bereich und Überschrift, aber nicht die Ergebnisse.
  Namen, Geburtsdatum und Standort fügt Hera nicht hinzu. Was du selbst schreibst, geht auch mit. Deinen eigenen Namen, E-Mail-Adressen,
  Telefon- und Versicherungsnummern und IBANs nimmt sie heraus, soweit sie sie erkennt. Du siehst vor dem Zustimmen, was gesendet wird, und
  kannst Gesundheitswerte davon ausnehmen. Bei Anthropic gelten eigene Regeln: [Datenschutzerklärung von
  Anthropic](https://www.anthropic.com/legal/privacy) (Englisch).
- **ElevenLabs.** Trägst du einen eigenen Schlüssel ein und verwendest eine der Stimmen dort, geht der Sprechtext einer Einheit an
  ElevenLabs. Gesundheitswerte fügt Hera nicht hinzu. Eine selbst geschriebene Einheit geht so hin, wie du sie geschrieben hast. Dort gilt
  die Datenschutzerklärung von ElevenLabs.
- **Dein Mac.** Schaltest du es ein, schickt das iPhone seine Ergebnisse verschlüsselt über dein eigenes WLAN an deinen Mac, nicht übers
  Internet.
- **Teilen mit Menschen, die du einlädst.** Aus, bis du es benutzt. Für jede Person wählst du, was sie sieht: Health Score, Körper, Geist,
  Seele, Erholung, Schlaf, Belastung, Stress, Energie, Ernährung, die letzte Nacht, Trainings, Schritte, Ruhepuls und HRV, biologisches
  Alter, Name, Fortschritt und Zieldatum einzelner Ziele; und wie viele Tage zurück. Der Name, den du dafür einträgst, geht mit. Chats, Notizen,
  Antworten im Journal und Laborwerte gehen nie mit. Dein Gerät verschlüsselt die Datei so, dass nur die Hera dieser Person sie lesen kann
  (X25519, ChaCha20-Poly1305). Du gibst sie selbst weiter, zum Beispiel mit AirDrop oder einem Messenger. Über einen Server von Binisoft
  geht sie nicht. In einer Einladung stehen nur dieser Name und ein Schlüssel, keine Werte, und sie gilt drei Tage. Du kannst jederzeit
  pausieren oder jemanden entfernen. Kommt 30 Tage keine neue Datei, zeigt die Hera der anderen Person deine Werte nicht mehr und löscht
  sie, sobald sie das nächste Mal geöffnet wird. Was jemand schon gesehen hat, kann niemand zurückholen.

Deine Schlüssel für Claude und ElevenLabs liegen in deinem iCloud-Schlüsselbund. Andere Apps von Binisoft auf deinen Geräten können sie
mitbenutzen, und jeder Schlüssel geht nur an den Dienst, zu dem er gehört. Teilst du mit jemandem, liegen dort auch eure Namen, deine
Auswahl für die Person und die Schlüssel dafür, damit deine anderen Geräte sie kennen. Gesundheitswerte stehen nicht darin.

Was du selbst exportierst oder teilst, geht dorthin, wohin du es schickst.

## Was Binisoft bekommt

Keine Gesundheitsdaten und keine Einträge. Hera hat keine Analyse und schickt von sich aus keine Berichte. Das Protokoll in Hera bleibt auf
deinem Gerät, bis du es kopierst. Gesundheitswerte stehen nicht darin.

Manches kommt von Apple: Absturzberichte, wenn du sie in den Einstellungen des iPhones mit App-Entwicklern teilst. Testest du Hera über
TestFlight, gibt Apple außerdem Absturzberichte an Binisoft weiter, wie oft du die Testversion geöffnet hast und auf welchem Gerät, das
Feedback, das du schickst, und deinen Namen mit E-Mail-Adresse, wenn du per E-Mail eingeladen wurdest.

## Aufhören, exportieren, löschen

- **Aufhören:** Nimm die Erlaubnis in den Einstellungen des iPhones unter Datenschutz & Sicherheit → Health → Hera zurück. Claude,
  ElevenLabs, den Mac und das Teilen schaltest du in Hera aus.
- **Exportieren:** Einstellungen → Exportieren. Du bekommst Dateien, die du überall öffnen kannst.
- **Löschen:** Einstellungen → Löschen entfernt die Gesundheitsdaten auf diesem Gerät oder alles, auch deine Einträge in iCloud. Chats
  löschst du einzeln oder alle auf einmal; beim Löschen der Gesundheitsdaten bleiben sie. Ein Chat im Papierkorb ist nach 30 Tagen weg.
  Löschst du alles, endet auch das Teilen. Apple Health selbst bleibt, wie es ist. Löschst du nur die App, verschwindet ihre Datenbank auf
  dem Gerät, aber deine Einträge in iCloud bleiben. Nimm also zuerst Einstellungen → Löschen.

Was schon an Anthropic oder ElevenLabs gegangen ist, löschst du dort.

## Deine Rechte

Nach der DSGVO darfst du deine Daten ansehen, berichtigen, mitnehmen und löschen, eine Einwilligung widerrufen und der Nutzung
widersprechen. Deine Daten sind bei dir, darum machst du das alles selbst in Hera. Findest du, dass etwas nicht stimmt, kannst du dich bei
einer Datenschutzbehörde beschweren, zum Beispiel bei der in deinem Land.

## Kinder

Hera ist nicht für Menschen unter 16 gedacht.

## Änderungen

Ändert sich hier etwas, ändert sich auch das Datum. Jede frühere Fassung bleibt im Verlauf dieser Datei sichtbar.

Zuletzt geändert: 24. Dezember 2026
