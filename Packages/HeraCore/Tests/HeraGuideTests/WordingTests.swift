import Foundation
import HeraBase
import Testing
@testable import HeraGuide

@Suite("Wording")
struct WordingTests {
    @Test("No text is empty or has stray spaces")
    func complete() {
        for item in GuideTexts.all {
            for text in [item.text.en, item.text.de] {
                #expect(!text.isEmpty, "\(item.place)")
                #expect(text == text.trimmingCharacters(in: .whitespacesAndNewlines), "\(item.place)")
                #expect(!text.contains("  ") && !text.contains(" ,") && !text.contains(" ."), "\(item.place): \(text)")
            }
        }
    }

    @Test("Texts fit their place")
    func lengths() {
        for item in GuideTexts.all {
            let limit = switch item.role {
            case .title: 48
            case .tip: 230
            case .body: 340
            case .long: 440
            }
            for text in [item.text.en, item.text.de] { #expect(text.count <= limit, "\(item.place) has \(text.count): \(text)") }
        }
    }

    @Test("Sentences end with a full stop, titles don't")
    func endings() {
        for item in GuideTexts.all where item.role == .title {
            #expect(!item.text.en.hasSuffix(".") && !item.text.de.hasSuffix("."), "\(item.place)")
        }
        for item in GuideTexts.all where item.role == .long || item.role == .tip {
            for text in [item.text.en, item.text.de] {
                #expect(text.hasSuffix(".") || text.hasSuffix("?") || text.hasSuffix(".“"), "\(item.place): \(text)")
            }
        }
    }

    @Test("No emojis, no exclamation marks, no long dashes")
    func calm() {
        for item in GuideTexts.all {
            for text in [item.text.en, item.text.de] {
                #expect(!text.unicodeScalars.contains { $0.properties.isEmojiPresentation }, "\(item.place)")
                #expect(!text.contains("!") && !text.contains("—"), "\(item.place): \(text)")
            }
        }
    }

    /// Words that would sound like a diagnosis, a cause, a promise, a fright or a reproach.
    private static let banned = [
        #"\bdiagnos(e|es|ed|is|tic)\b"#, #"\bcures?\b"#, #"\btreats?\b"#, #"\bclinically (proven|validated)\b"#, #"\bmedical[- ]grade\b"#,
        #"\bdoctor[- ]approved\b"#, #"\bFDA[- ](cleared|approved)\b"#, #"\bprevents? (disease|illness|heart attacks?|cancer|diabetes)\b"#,
        #"\byou (have|suffer from) (a |an )?(infection|arrhythmia|apn(o)?ea|hypertension|diabetes|depression|disease)\b"#,
        #"\bguarantee[sd]?\b"#, #"\b(will|adds?) .{0,20}years? (to your life|longer)\b"#, #"\byou are (healthy|sick|ill)\b"#,
        #"\babnormal\b"#, #"\btoo high\b"#, #"\bdangerous\b"#, #"\bcauses?\b"#, #"\bcaused by\b"#, #"\bbecause of\b"#, #"\bproves?\b"#,
        #"\bsigns? of\b"#, #"\bapn(o)?ea\b"#, #"\bovertraining\b"#, #"\bsweet spot\b"#, #"\binjur(y|ies)\b"#, #"\bnervous system\b"#,
        #"\bdiagnostizier"#, #"\bheilt?\b"#, #"\bmedizinisch geprüft\b"#, #"\bklinisch (bewiesen|validiert)\b"#, #"\bgarantier"#,
        #"\bdu (hast|leidest an) (eine[n]? )?(infektion|bluthochdruck|diabetes|depression|krankheit)\b"#, #"\bverursach"#, #"\bbeweis"#,
        #"\bgefährlich"#, #"\bapnoe"#, #"\bschlafapnoe\b"#, #"\bkrankhaft"#, #"\bübertraining\b"#, #"\bverletzung"#, #"\bzu hoch\b"#, #"\bnervensystem\b"#,
        #"\bguilt"#, #"\bashamed?\b"#, #"\blazy\b"#, #"\bfailed\b"#, #"\bpunish"#, #"\bhurry\b"#, #"\bstreaks?\b"#, #"\bno excuses?\b"#, #"\bperfect body\b"#,
        #"\bschuld(ig|en)?\b"#, #"\bschlechtes gewissen\b"#, #"\bschäm"#, #"\bfaul(heit)?\b"#, #"\bversagt?\b"#, #"\bbestraf"#, #"\bbeeil"#, #"\bsünd"#, #"\btraumfigur\b"#, #"\bmach(t|en) dick\b"#,
    ]
    /// A sentence that says no may name the thing it denies: "Hera's scores are not clinically validated."
    private static let denials = ["not ", "never ", "cannot", "can't", "n't ", "no ", "kein", "nicht", "nie "]

    @Test("No banned words outside a denial")
    func bannedWords() throws {
        let patterns = try Self.banned.map { try NSRegularExpression(pattern: $0, options: .caseInsensitive) }
        for item in GuideTexts.all where !item.place.hasPrefix("source") {
            for text in [item.text.en, item.text.de] {
                for sentence in text.components(separatedBy: ". ") {
                    let lower = sentence.lowercased() + " "
                    if Self.denials.contains(where: lower.contains) { continue }
                    let range = NSRange(sentence.startIndex..., in: sentence)
                    for pattern in patterns {
                        #expect(pattern.firstMatch(in: sentence, range: range) == nil, "\(item.place) [\(pattern.pattern)]: \(sentence)")
                    }
                }
            }
        }
    }

    @Test("German is German and English is English")
    func languages() {
        let english = [" the ", " and ", " your ", " with ", " you ", " is ", " are ", " of ", " for ", " or "]
        let german = [" und ", " der ", " die ", " das ", " mit ", " dein ", " deine ", " nicht ", " ist ", " oder "]
        for item in GuideTexts.all {
            let de = " " + words(item.text.de) + " ", en = " " + words(item.text.en) + " "
            for word in german { #expect(!en.contains(word), "\(item.place) [\(word)]: \(item.text.en)") }
            // Titles of sources may hold the name of an institution or an author.
            if item.place.hasPrefix("source") { continue }
            for word in english { #expect(!de.contains(word), "\(item.place) [\(word)]: \(item.text.de)") }
            #expect(!item.text.en.contains { "äöüßÄÖÜ".contains($0) }, "\(item.place): \(item.text.en)")
            // Longer texts can't be the same in both languages.
            if item.text.en.count > 30 { #expect(item.text.en != item.text.de, "\(item.place)") }
        }
    }

    @Test("German speaks to a friend and spells like in Austria")
    func austrian() {
        for item in GuideTexts.all {
            let text = " " + words(item.text.de) + " "
            for word in [" Ihnen ", " Ihre ", " Ihren ", " Januar ", " Quark ", " Kartoffeln ", " Sahne ", " Tomaten ", " Brötchen ", " Krankenhaus "] {
                #expect(!text.contains(word), "\(item.place) [\(word)]: \(item.text.de)")
            }
            // A line break between a number and its percent sign looks broken.
            #expect(!item.text.de.contains(" %"), "\(item.place): \(item.text.de)")
        }
    }

    /// Names in quotation marks are quoted as they are written in the other app.
    private func words(_ text: String) -> String {
        text.replacingOccurrences(of: "„[^“]*“", with: "", options: .regularExpression)
            .components(separatedBy: CharacterSet(charactersIn: " \u{00A0},.:;?()→/")).joined(separator: " ")
    }
}
