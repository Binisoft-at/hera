# Privacy

[Deutsch](#datenschutz)

This page is about **Hera – Your Health Buddy** for iPhone, iPad, Mac and Apple Watch.

**In short:** Your own devices work out every number, not a server. Hera has no accounts, no ads, no analytics and no tracking. Binisoft can
never read your health data. Something leaves your devices only if you switch it on. What you share with a person you invite goes through
our relay, locked so that we can't open it either.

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

Test versions have a button for notes on what you notice. Hera adds a picture of the page, which can show your health values. Notes and
pictures stay on this device, not in iCloud and not in its backup.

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
- **Test notes to Claude** (test versions only). If you connect a private repository on GitHub, a tap sends your notes there: texts,
  pictures and files, the page, the time, your device, the version of Hera and her log. The pictures can show your health values. GitHub is a
  company in the USA with [its own terms](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement).
  Whoever may open the repository can see everything in it, and a chat with Claude that follows it reads it, so it reaches Anthropic too. It
  stays there until you delete the repository. Hera doesn't send to a public one. The token is in your iCloud Keychain, only opens what you
  allowed on GitHub, and your other Binisoft apps use it too.
- **Your Mac.** If you switch it on, the iPhone sends its results to your Mac, encrypted and over your own Wi-Fi, not over the internet.
- **Sharing with people you invite.** Off until you use it. Then the numbers you choose go through Binisoft's relay, encrypted for each
  person. What that means is below under [Sharing with people you invite](#sharing-with-people-you-invite).

Your keys for Claude and ElevenLabs are in your iCloud Keychain. Other Binisoft apps on your devices can use them too, and each key only
goes to the service it belongs to. If you share with somebody, the names of both of you, what you chose for them and when, a break, the day
you last waved and the keys for it are in your iCloud Keychain too, so that your other devices know them. Every device also keeps its own
copy, so that nothing you decided gets lost. There are no health values in it. Hera gives every device a random number, to know which of
yours sends. It is in the device's keychain, where it stays even after you delete Hera, in its backup and, once you share, in your iCloud
Keychain and in the locked note described below. Neither we nor the people you share with can read it. When you stop sharing with somebody,
Hera remembers that for three months, with a random number and the day and without a name. She does the same with an invitation that is
over.

What you export or share yourself goes where you send it.

## Sharing with people you invite

Off until you use it, from the age of 16, and only after you have agreed in Hera.

**What somebody sees.** You choose it for each person: Health Score, Body, Mind, Soul, Recovery, Sleep, Strain, Stress, Energy, Nutrition,
last night's sleep, workouts, steps, resting heart rate and HRV, Biological Age, name, progress and target date of goals you pick; and how
many days back. The name you type for them goes along, and a wave if you send one. Chats, notes, journal answers and lab values never do. If
you invited somebody, your numbers go out only once you have said yes to the person who answered. If you accept an invitation, yours go out
right away.

**How it gets there.** Hera sends new numbers by herself, also while she is closed. Before that, your device locks them so that only that
person's Hera can open them (end-to-end encryption with X25519 and ChaCha20-Poly1305). A note in it is locked once more: what you chose for
the person, your name, a break, when you decided that, and which of your devices sends. Only your own other devices can read it, so that
none of them sends something old. The locked parcel goes through Binisoft's relay, a small server at Cloudflare. There it stays until the
next one replaces it, for 30 days at most. A replaced or deleted parcel can be restored from the database for 7 more days; the 30 days
already include them. You can also hand your numbers over yourself as a file, for example with AirDrop. If your version of Hera doesn't have
the relay yet, that is the only way: then nothing goes out by itself, and nothing reaches Binisoft.

**An invitation** has only your name and a key in it, no numbers, and is good for three days. All of it is in the link, the QR code or the
file, and the relay never gets to see that part of the link. The answer goes through the relay as a locked parcel with the other person's
name and key. Once the Hera of the person who invited has fetched it, only a short mark without a name stays there. The first answer counts,
and until it is fetched, whoever else has the link could read the name in it. So give the link only to the person you mean. Before you say yes
to an answer, both of you see the same code in Hera: compare it if you want to be sure who answered.

**What the relay stores.** For each letterbox: a number that says nothing about you, a fingerprint of the password that opens it, the newest
locked parcel, a random mark that changes with every parcel, the time when it is deleted, and whether it belongs to an invitation. Your two
devices work out number, password and key themselves, and the key never reaches the relay. Apart from that it stores nothing: no names, no
accounts, no IP addresses. And we keep no log of who asks for what.

**What the relay can still see.** Never your numbers, but that two letterboxes are in use and belong together, when something is put in or
fetched, roughly how large it is, and the IP address a request comes from. The relay uses the IP address only for a moment, to limit how
much one connection can ask for in a minute. Cloudflare, a company in the USA, runs the relay for us as our processor. The database runs and
stores its data only in the European Union. Your request itself can arrive at a Cloudflare server in another country. How Cloudflare handles
the data of its own network is in [Cloudflare's privacy policy](https://www.cloudflare.com/privacypolicy/).

**What others show you.** Your iPhone, iPad and Mac fetch it from the relay and keep it only on the device, until something newer comes or
30 days are over.

**Pausing and stopping.** You can pause or remove somebody at any time. As soon as Hera is online on your iPhone or iPad, a parcel without
numbers takes the place of the last one, and the other person's Hera deletes your numbers when she is next opened. If you share by file,
they learn it from the next file. After 30 days without anything new, their Hera no longer shows your numbers and deletes them when she is
next opened. What somebody has already seen, nobody can take back.

**Legal basis.** Your explicit consent, which Hera asks for before the first number goes out (Art. 6(1)(a) and Art. 9(2)(a) GDPR). You
withdraw it by removing the people you share with. For the limit by IP address it is our interest in keeping the relay running (Art. 6(1)(f)
GDPR). We use nothing of this for advertising and sell nothing.

## What Binisoft receives

No health data and no entries that we could read. If you share with somebody, the locked parcels described above lie on our relay, and we
have no key for them. No other health data and no other entries reach us. Hera has no analytics and sends no reports by herself. The log in
Hera stays on your device until you copy it. It contains no health values. Test notes with their pictures only go where you send them
yourself. If you send them to us, we see what is in them.

Some things come from Apple: crash reports, if you share them with app developers in the iPhone's settings. While you test Hera through
TestFlight, Apple also gives Binisoft crash reports, how often you opened the test version and on which device, the feedback you send, and
your name and e-mail address if you were invited by e-mail.

## Stopping, exporting, deleting

- **Stop:** Take back the permission in the iPhone's settings under Privacy & Security → Health → Hera. Switch off Claude, ElevenLabs, the
  Mac or sharing in Hera.
- **Export:** Settings → Export. You get files you can open anywhere.
- **Delete:** Settings → Delete removes the health data on this device, or everything, including your entries in iCloud. You delete chats
  one by one or all at once; deleting the health data leaves them. A chat in the trash is gone after 30 days. Test notes stay too when you
  delete the health data. You delete them in their list, and exported ones go by themselves after 30 days. Deleting everything also ends
  sharing. Be online for that, so that the others learn of it. Apple Health itself stays as it is. If you only delete the app, its database
  on the device goes with it, but your entries in iCloud stay, and so do your keys and the people you share with, in your iCloud Keychain
  and in the keychain of the device. Your last locked parcel then stays on the relay for up to 30 days, and those people can see your last
  numbers just as long. So use Settings → Delete first.

What was already sent to Anthropic or ElevenLabs you delete there.

## Your rights

Under the GDPR you have the right to see, correct, take with you and delete your data, to withdraw consent and to object to its use. Your
data is with you, so you can do all of this in Hera yourself. On our relay we can't tell which parcel is yours. When you remove a person in
Hera, Hera replaces the parcel there as soon as your device is online. If you think something is wrong, you can complain to a data
protection authority, for example the one in your country.

## Children

Hera isn't meant for people under 16.

## Changes

When something changes here, the date below changes too. Every earlier version stays visible in the history of this file.

Last changed: 29 December 2026

---

# Datenschutz

[English](#privacy)

Diese Seite gilt für **Hera – Your Health Buddy** auf iPhone, iPad, Mac und Apple Watch.

**Kurz gesagt:** Deine eigenen Geräte rechnen jede Zahl selbst aus, kein Server. Hera hat keine Konten, keine Werbung, keine Analyse und
kein Tracking. Binisoft kann deine Gesundheitsdaten nie lesen. Etwas verlässt deine Geräte nur, wenn du es einschaltest. Was du mit einer
Person teilst, die du einlädst, geht über unser Relay, so verschlossen, dass auch wir es nicht öffnen können.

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

Testversionen haben einen Knopf für Notizen zu dem, was dir auffällt. Hera legt ein Bild der Seite dazu, und darauf können deine
Gesundheitswerte stehen. Notizen und Bilder bleiben auf diesem Gerät, nicht in iCloud und nicht in seinem Backup.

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
- **Testnotizen an Claude** (nur Testversionen). Verbindest du ein privates Repository auf GitHub, schickt ein Tipp deine Notizen dorthin:
  Texte, Bilder und Dateien, die Seite, die Zeit, dein Gerät, die Version von Hera und ihr Protokoll. Die Bilder können deine
  Gesundheitswerte zeigen. GitHub ist eine Firma in den USA mit [eigenen
  Regeln](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement) (Englisch). Wer das Repository öffnen
  darf, sieht alles darin, und ein Chat mit Claude, der ihm folgt, liest es. So kommt es auch zu Anthropic. Es bleibt dort, bis du das
  Repository löschst. An ein öffentliches schickt Hera nichts. Der Token liegt in deinem iCloud-Schlüsselbund, öffnet nur, was du auf GitHub
  erlaubt hast, und deine anderen Apps von Binisoft benutzen ihn mit.
- **Dein Mac.** Schaltest du es ein, schickt das iPhone seine Ergebnisse verschlüsselt über dein eigenes WLAN an deinen Mac, nicht übers
  Internet.
- **Teilen mit Menschen, die du einlädst.** Aus, bis du es benutzt. Dann gehen die Werte, die du auswählst, für jede Person verschlüsselt
  über das Relay von Binisoft. Was das heißt, steht unten unter [Teilen mit Menschen, die du
  einlädst](#teilen-mit-menschen-die-du-einlädst).

Deine Schlüssel für Claude und ElevenLabs liegen in deinem iCloud-Schlüsselbund. Andere Apps von Binisoft auf deinen Geräten können sie
mitbenutzen, und jeder Schlüssel geht nur an den Dienst, zu dem er gehört. Teilst du mit jemandem, liegen dort auch eure Namen, was du für
die Person ausgewählt hast und wann, eine Pause, der Tag, an dem du zuletzt gewinkt hast, und die Schlüssel dafür, damit deine anderen
Geräte sie kennen. Jedes Gerät behält auch eine eigene Kopie, damit nichts verloren geht, was du entschieden hast. Gesundheitswerte stehen
nicht darin. Hera gibt jedem Gerät eine zufällige Nummer, damit klar ist, welches von deinen schickt. Sie liegt im Schlüsselbund des Geräts
und bleibt dort, auch wenn du Hera löschst. Außerdem steht sie in seinem Backup und, sobald du teilst, in deinem iCloud-Schlüsselbund und in
der verschlossenen Notiz, die weiter unten beschrieben ist. Weder wir noch die Menschen, mit denen du teilst, können sie lesen. Teilst du
mit jemandem nicht mehr, merkt sich Hera das drei Monate lang, mit einer zufälligen Nummer und dem Tag und ohne Namen. Bei einer erledigten
Einladung macht sie es genauso.

Was du selbst exportierst oder teilst, geht dorthin, wohin du es schickst.

## Teilen mit Menschen, die du einlädst

Aus, bis du es benutzt, ab 16 Jahren und erst, wenn du in Hera zugestimmt hast.

**Was jemand sieht.** Du wählst es für jede Person: Health Score, Körper, Geist, Seele, Erholung, Schlaf, Belastung, Stress, Energie,
Ernährung, die letzte Nacht, Trainings, Schritte, Ruhepuls und HRV, biologisches Alter, Name, Fortschritt und Zieldatum einzelner Ziele; und
wie viele Tage zurück. Der Name, den du dafür einträgst, geht mit, und ein Winken, wenn du winkst. Chats, Notizen, Antworten im Journal und
Laborwerte gehen nie mit. Hast du jemanden eingeladen, gehen deine Werte erst hinaus, wenn du zu der Person Ja gesagt hast, die geantwortet
hat. Nimmst du eine Einladung an, gehen deine gleich hinaus.

**Wie es dorthin kommt.** Neue Werte schickt Hera von selbst, auch wenn sie nicht offen ist. Vorher verschließt dein Gerät sie so, dass nur
die Hera dieser Person sie öffnen kann (Ende-zu-Ende-Verschlüsselung mit X25519 und ChaCha20-Poly1305). Eine Notiz darin ist noch einmal
verschlossen: was du für die Person ausgewählt hast, dein Name, eine Pause, wann du das entschieden hast und welches deiner Geräte schickt.
Nur deine eigenen anderen Geräte können sie lesen, damit keines von ihnen etwas Altes schickt. Das verschlossene Paket geht über das Relay
von Binisoft, einen kleinen Server bei Cloudflare. Dort bleibt es, bis das nächste es ersetzt, höchstens 30 Tage. Ein ersetztes oder
gelöschtes Paket lässt sich noch 7 Tage lang aus der Datenbank wiederherstellen; diese 7 Tage sind in den 30 schon enthalten. Du kannst
deine Werte auch selbst als Datei weitergeben, zum Beispiel mit AirDrop. Hat deine Version von Hera das Relay noch nicht, ist das der
einzige Weg: Dann geht nichts von selbst hinaus, und nichts kommt zu Binisoft.

**In einer Einladung** stehen nur dein Name und ein Schlüssel, keine Werte, und sie gilt drei Tage. Das alles steckt im Link, im QR-Code
oder in der Datei, und diesen Teil des Links bekommt das Relay nie zu sehen. Die Antwort geht als verschlossenes Paket mit Name und
Schlüssel der anderen Person über das Relay. Hat die Hera der Person, die eingeladen hat, sie abgeholt, bleibt dort nur ein kurzes Zeichen
ohne Namen. Die erste Antwort zählt, und bis sie abgeholt ist, könnte den Namen darin auch lesen, wer den Link sonst noch hat. Gib den Link
darum nur der Person, die du meinst. Bevor du Ja zu einer Antwort sagst, seht ihr beide in Hera denselben Code: Vergleicht ihn, wenn du
sichergehen willst, wer geantwortet hat.

**Was das Relay speichert.** Zu jedem Postfach: eine Nummer, die nichts über dich sagt, einen Fingerabdruck des Passworts, das es öffnet,
das neueste verschlossene Paket, ein zufälliges Zeichen, das sich mit jedem Paket ändert, die Zeit, zu der es gelöscht wird, und ob es zu
einer Einladung gehört. Nummer, Passwort und Schlüssel rechnen eure beiden Geräte selbst aus, und der Schlüssel kommt nie zum Relay. Sonst
speichert es nichts: keine Namen, keine Konten, keine IP-Adressen. Und wir führen kein Protokoll darüber, wer was abruft.

**Was das Relay trotzdem sehen kann.** Nie deine Werte, aber dass zwei Postfächer benutzt werden und zusammengehören, wann etwas hineinkommt
oder abgeholt wird, wie groß es ungefähr ist und von welcher IP-Adresse eine Anfrage kommt. Die IP-Adresse verwendet das Relay nur für einen
Moment, um zu begrenzen, wie viel ein Anschluss in einer Minute abfragen kann. Cloudflare, eine Firma in den USA, betreibt das Relay für uns
als Auftragsverarbeiter. Die Datenbank läuft und speichert nur in der Europäischen Union. Deine Anfrage selbst kann bei einem Server von
Cloudflare in einem anderen Land ankommen. Wie Cloudflare mit den Daten seines eigenen Netzes umgeht, steht in der [Datenschutzerklärung von
Cloudflare](https://www.cloudflare.com/privacypolicy/) (Englisch).

**Was andere dir zeigen.** Dein iPhone, dein iPad und dein Mac holen es beim Relay ab und behalten es nur auf dem Gerät, bis etwas Neueres
kommt oder 30 Tage um sind.

**Pausieren und aufhören.** Du kannst jederzeit pausieren oder jemanden entfernen. Sobald Hera auf deinem iPhone oder iPad online ist, kommt
ein Paket ohne Werte an die Stelle des letzten, und die Hera der anderen Person löscht deine Werte, wenn sie das nächste Mal geöffnet wird.
Teilst du mit Dateien, erfährt sie es mit der nächsten Datei. Kommt 30 Tage nichts Neues, zeigt die Hera der anderen Person deine Werte
nicht mehr und löscht sie beim nächsten Öffnen. Was jemand schon gesehen hat, kann niemand zurückholen.

**Rechtsgrundlage.** Deine ausdrückliche Einwilligung, um die Hera dich bittet, bevor der erste Wert hinausgeht (Art. 6 Abs. 1 lit. a und
Art. 9 Abs. 2 lit. a DSGVO). Du widerrufst sie, indem du die Personen entfernst, mit denen du teilst. Bei der Begrenzung nach IP-Adresse ist
es unser Interesse, dass das Relay läuft (Art. 6 Abs. 1 lit. f DSGVO). Wir verwenden nichts davon für Werbung und verkaufen nichts.

## Was Binisoft bekommt

Keine Gesundheitsdaten und keine Einträge, die wir lesen könnten. Teilst du mit jemandem, liegen auf unserem Relay die verschlossenen Pakete
von oben, und wir haben keinen Schlüssel dafür. Andere Gesundheitsdaten oder Einträge kommen nicht zu uns. Hera hat keine Analyse und schickt
von sich aus keine Berichte. Das Protokoll in Hera bleibt auf deinem Gerät, bis du es kopierst. Gesundheitswerte stehen nicht darin.
Testnotizen mit ihren Bildern gehen nur dorthin, wohin du sie selbst schickst. Schickst du sie uns, sehen wir, was darin steht.

Manches kommt von Apple: Absturzberichte, wenn du sie in den Einstellungen des iPhones mit App-Entwicklern teilst. Testest du Hera über
TestFlight, gibt Apple außerdem Absturzberichte an Binisoft weiter, wie oft du die Testversion geöffnet hast und auf welchem Gerät, das
Feedback, das du schickst, und deinen Namen mit E-Mail-Adresse, wenn du per E-Mail eingeladen wurdest.

## Aufhören, exportieren, löschen

- **Aufhören:** Nimm die Erlaubnis in den Einstellungen des iPhones unter Datenschutz & Sicherheit → Health → Hera zurück. Claude,
  ElevenLabs, den Mac und das Teilen schaltest du in Hera aus.
- **Exportieren:** Einstellungen → Exportieren. Du bekommst Dateien, die du überall öffnen kannst.
- **Löschen:** Einstellungen → Löschen entfernt die Gesundheitsdaten auf diesem Gerät oder alles, auch deine Einträge in iCloud. Chats
  löschst du einzeln oder alle auf einmal; beim Löschen der Gesundheitsdaten bleiben sie. Ein Chat im Papierkorb ist nach 30 Tagen weg.
  Auch Testnotizen bleiben dabei. Du löschst sie in ihrer Liste, und exportierte verschwinden nach 30 Tagen von selbst.
  Löschst du alles, endet auch das Teilen. Sei dabei online, damit die anderen es erfahren. Apple Health selbst bleibt, wie es ist. Löschst
  du nur die App, verschwindet ihre Datenbank auf dem Gerät, aber deine Einträge in iCloud bleiben, ebenso deine Schlüssel und die Menschen,
  mit denen du teilst, in deinem iCloud-Schlüsselbund und im Schlüsselbund des Geräts. Dein letztes verschlossenes Paket bleibt dann noch
  bis zu 30 Tage auf dem Relay, und genauso lange können diese Menschen deinen letzten Stand sehen. Nimm also zuerst Einstellungen →
  Löschen.

Was schon an Anthropic oder ElevenLabs gegangen ist, löschst du dort.

## Deine Rechte

Nach der DSGVO darfst du deine Daten ansehen, berichtigen, mitnehmen und löschen, eine Einwilligung widerrufen und der Nutzung
widersprechen. Deine Daten sind bei dir, darum machst du das alles selbst in Hera. Auf unserem Relay können wir nicht erkennen, welches
Paket deines ist. Entfernst du in Hera eine Person, ersetzt Hera das Paket dort, sobald dein Gerät online ist. Findest du, dass etwas nicht
stimmt, kannst du dich bei einer Datenschutzbehörde beschweren, zum Beispiel bei der in deinem Land.

## Kinder

Hera ist nicht für Menschen unter 16 gedacht.

## Änderungen

Ändert sich hier etwas, ändert sich auch das Datum. Jede frühere Fassung bleibt im Verlauf dieser Datei sichtbar.

Zuletzt geändert: 29. Dezember 2026
