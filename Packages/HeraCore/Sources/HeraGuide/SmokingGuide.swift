import Foundation
import HeraBase

/// What helps with stopping. Calm and factual: nobody smokes because they don't know better, and nobody stops because of blame.
public enum SmokingGuide {
    public static let tips: [GuideTip] = [
        tip("calendar", "Pick a day", "Such dir einen Tag aus",
            "Choose a date in the next two weeks and tell someone about it.",
            "Wähl ein Datum in den nächsten zwei Wochen und erzähl jemandem davon."),
        tip("phone.fill", "Talk to someone", "Sprich mit jemandem",
            "In Austria the Rauchfrei Telefon helps free of charge: 0800 810 013.",
            "In Österreich hilft dir das Rauchfrei Telefon kostenlos: 0800 810 013."),
        tip("cross.case", "Get help for the body", "Hol dir Hilfe für den Körper",
            "Nicotine patches, gum and medicines make it easier. Your doctor or pharmacy knows what suits you.",
            "Nikotinpflaster, Nikotinkaugummis und Medikamente machen es leichter. Deine Ärztin, dein Arzt oder die Apotheke weiß, was zu dir passt."),
        tip("cup.and.saucer.fill", "Plan for the hard moments", "Plane für schwere Momente",
            "With coffee, after a meal, under stress: decide now what you will do then instead of smoking.",
            "Beim Kaffee, nach dem Essen, bei Stress: Überleg dir jetzt schon, was du dann machst, statt zu rauchen."),
        tip("arrow.counterclockwise", "Several tries are normal", "Mehrere Anläufe sind normal",
            "Most people need more than one. If you do smoke again, the days before are not lost.",
            "Die meisten brauchen mehr als einen. Rauchst du doch einmal, sind die Tage davor nicht verloren."),
    ]

    public static let goodToKnow = both(
        "In the first weeks many people feel restless and sleep worse. That usually gets better, so give your numbers some time.",
        "In den ersten Wochen sind viele unruhig und schlafen schlechter. Das wird meist besser, also gib deinen Werten etwas Zeit.")
}
