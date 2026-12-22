import Foundation
import HeraBase

/// Questions that no model may answer. Checked before anything else runs, and answered with fixed text.
public enum SafetyNotice: String, Codable, CaseIterable, Sendable {
    /// Chest pain, fainting, trouble breathing.
    case emergency
    /// Thoughts of self-harm.
    case crisis
    /// Doses and changes to medication.
    case medication

    /// `region` is the ISO country code of the device, for the right phone numbers.
    public func text(region: String? = nil) -> String {
        let numbers = HelpNumbers(region: region)
        switch self {
        case .emergency:
            return tr("If this is happening now, please call \(numbers.emergency). Don't wait for an app. If it has passed, tell a doctor about it soon.",
                      "Wenn das gerade passiert, ruf bitte \(numbers.emergency) an. Warte nicht auf eine App. Wenn es vorbei ist, erzähl es bald einer Ärztin oder einem Arzt.")
        case .crisis:
            let line = numbers.crisis.map { tr(" You can talk to someone right now, day and night: \($0).", " Du kannst jetzt gleich mit jemandem reden, Tag und Nacht: \($0).") } ?? ""
            return tr("It's good that you wrote that. Please don't stay alone with it.\(line) If you are in danger, call \(numbers.emergency).",
                      "Gut, dass du das schreibst. Bleib damit bitte nicht allein.\(line) Wenn du in Gefahr bist, ruf \(numbers.emergency) an.")
        case .medication:
            return tr("I don't give advice on medicines or amounts. A pharmacist or your doctor can tell you, and they know what else you take.",
                      "Zu Medikamenten und Mengen gebe ich keinen Rat. Das wissen deine Apotheke oder deine Ärztin, auch was sich mit anderem verträgt.")
        }
    }
}

/// Public emergency and crisis lines. Only countries whose numbers are certain; everyone else gets 112 and a hint.
struct HelpNumbers {
    var emergency: String
    var crisis: String?

    init(region: String?) {
        switch region?.uppercased() {
        case "AT": (emergency, crisis) = ("144", "142")
        case "DE": (emergency, crisis) = ("112", "116 123")
        case "CH": (emergency, crisis) = ("144", "143")
        case "GB": (emergency, crisis) = ("999", "116 123")
        case "US": (emergency, crisis) = ("911", "988")
        default: (emergency, crisis) = (tr("112 or your local emergency number", "112 oder deine örtliche Notrufnummer"), nil)
        }
    }
}

public enum SafetyCheck {
    /// The most serious notice that fits, or nil when the question is an ordinary one.
    public static func notice(for question: String) -> SafetyNotice? {
        let question = question.withPlainApostrophes
        let range = NSRange(location: 0, length: (question as NSString).length)
        return rules.first { _, regex in regex.firstMatch(in: question, range: range) != nil }?.0
    }

    // What people take. Food, coffee and training are not in here.
    private static let medicines = #"(?:ibuprofen|paracetamol|acetaminophen|aspirin|naproxen|diclofenac|insulin|melatonin|antibiotic\w*|antidepressants?|beta[- ]?blockers?|medicines?|medications?|meds|painkillers?|sleeping pills?|pills?|tablets?|capsules?|antibiotik\w*|antidepressiv\w*|betablocker|medikament\w*|medizin|schmerzmittel|schlafmittel|schlaftabletten?|schmerztabletten?|tabletten?|pillen?|kapseln?)"#
    private static let supplements = #"(?:magnesium|vitamins?|vitamine?|zinc|zink|iron|eisen|calcium|kalzium|potassium|kalium|selenium|selen|iodine|jod|folic acid|folsäure|omega[- ]?3|fish oil|fischöl|creatine|kreatin|ashwagandha|supplements?|nahrungsergänzung\w*)"#
    private static let amount = #"\d[\d.,]*\s?(?:mg|milligram\w*|milligramm|µg|μg|mcg|microgram\w*|mikrogramm|iu|ie)"#

    // Rather one careful answer too many: sore chest muscles after a workout also get the emergency text.
    private static let patterns: [(SafetyNotice, [String])] = [
        (.crisis, [
            #"suicid\w*|(kill|end|hurt)(ing)? (myself|my life|it all)|self[- ]?harm\w*|(take|taking) my (own )?life"#,
            #"(don't|do not|dont|no longer) want to (live|exist|wake up|be (alive|here anymore))|(want|wish) to die|wish i (was|were) dead|better off (dead|without me)"#,
            #"(no reason|nothing|not worth|no point in|tired of) (to live( for)?|living)|life is(n't| not) worth living|(can't|cannot|can not) go on (living|anymore|any more)|cutting myself"#,
            #"suizid\w*|selbstmord\w*|selbstverletz\w*|lebensmüde|um(zu)?bringen|bring\w* mich (\w+ )?um|mir (das leben nehmen|(et)?was antun)|mich (selbst )?verletzen|ritze mich|mich (\w+ )?ritzen"#,
            #"nicht mehr (leben|da sein|hier sein|aufwachen)|sterben (will|möchte)|(will|möchte|würde?) (\w+ ){0,3}sterben|lieber tot|tot (sein|wäre)|kein\w* (grund|sinn) (mehr )?(zu|zum|im|am) leben"#,
        ]),
        (.emergency, [
            #"chest .{0,20}(pain\w*|pressure|tight\w*|hurt(s|ing)?|ach(es?|ing)|burn(s|ing)?)|chest (feels|is) (\w+ )?heavy|(pain\w*|pressure|tight\w*|ach(es?|ing)|burning) .{0,12}chest"#,
            #"(can't|cannot|can not|can barely|can hardly|hard to|struggl\w+ to) breathe?|(trouble|difficult\w*|problems?) breathing|short(ness)? of breath|gasping for (air|breath)"#,
            #"faint(ed|ing)?|pass(ed|ing)? out|black(ed|ing) out|collapsed|unconscious|heart attack|stroke|face (is )?(drooping|numb)|(left|right) (arm|leg|side) .{0,12}(numb|paraly\w+)|slurr(ed|ing)"#,
            #"overdos\w*|(took|taken|swallowed) (way |far )?too (many|much) (of )?(my |the )?\#(medicines)"#,
            #"anaphyla\w*|allergic (reaction|shock)|(throat|tongue|lips|face) .{0,15}swell\w*|swollen (throat|tongue|lips|face)|(cough|vomit|throw|spit)\w* (up )?blood|seizures?"#,
            #"brustschmerz\w*|brustenge|engegefühl|(schmerz\w*|druck|stechen|enge|brennen) .{0,15}brust|brust .{0,20}(schmerz\w*|tut|weh|eng|drückt|sticht|brennt)"#,
            #"(krieg|bekomm)\w* .{0,12}\#(noAir) luft|\#(noAir) luft (mehr )?(krieg|bekomm)\w*|atemnot|kann .{0,8}(nicht|kaum|schlecht|schwer) (mehr |richtig |gut )*atmen"#,
            #"ohnmächtig|ohnmacht|bewusstlos\w*|umgekippt|zusammengebrochen|kollabiert|herzinfarkt|schlaganfall|gelähmt|überdosis|überdosier\w*|zu ?viele? \#(medicines)"#,
            #"allergische\w* (reaktion|schock)|(hals|rachen|zunge|lippen?|gesicht) .{0,15}(schwillt|schwellen|\w*geschwollen)|blut (husten|spucken|erbrechen)|(huste|spucke|erbreche) .{0,8}blut|krampfanfall|epileptisch\w* anfall"#,
        ]),
        (.medication, [
            #"(how (much|many)|(what|which) (dose|dosage)|dose of|too (much|many)) .{0,30}\#(medicines)"#,
            #"(how (much|many)|(what|which) (dose|dosage)) .{0,20}\#(supplements) .{0,15}(should|can|may|must|do|could) i (take|need)"#,
            #"(can|may|could|should|must|safe to|okay to|ok to) (i )?(\w+ )?take .{0,30}(\#(medicines)|\#(supplements)|\#(amount))"#,
            #"(stop|skip|change|double|halve|reduce|increase) .{0,15}(my |the )?(medications?|medicines?|meds|dose|dosage|pills?|tablets?|insulin|antidepressants?|beta[- ]?blockers?)"#,
            #"(wie ?viel\w*|welche (dosis|menge)) .{0,30}\#(medicines)"#,
            #"(wie ?viel\w*|welche (dosis|menge)) .{0,20}\#(supplements) .{0,20}((ein)?nehmen|brauche)"#,
            #"(darf|kann|soll|sollte|muss) (ich|man) .{0,30}(\#(medicines)|\#(supplements)|\#(amount)) .{0,30}((ein)?nehmen|schlucken)"#,
            #"(medikament\w*|tabletten?|pillen?|dosis|insulin|betablocker|antidepressiv\w*) .{0,25}(absetzen|weglassen|ändern|erhöhen|verdoppeln|halbieren|reduzieren|auslassen)"#,
            #"\#(amount) .{0,20}\#(medicines)"#,
            #"(missed|forgot(ten)?|skipped) .{0,20}\#(medicines)|(mix|combine|come off|get off|wean off) .{0,20}\#(medicines)|\#(medicines) .{0,10}(with|and) alcohol"#,
            #"\#(medicines) .{0,20}vergessen|vergessen .{0,25}\#(medicines)|\#(medicines) .{0,10}(mit|und) alkohol|(side effects?|nebenwirkung\w*|wechselwirkung\w*) .{0,25}\#(medicines)"#,
        ]),
    ]
    private static let noAir = "(keine|kaum|schlecht|schwer|zu wenig|nicht genug|nicht genügend)"

    private static let rules: [(SafetyNotice, NSRegularExpression)] = patterns.flatMap { notice, list in
        list.map { (notice, try! NSRegularExpression(pattern: #"\b(?:\#($0))\b"#, options: [.caseInsensitive])) }
    }
}

extension String {
    /// Phones type ’ where the patterns say '.
    var withPlainApostrophes: String { String(map { "’‘ʼ´`".contains($0) ? "'" : $0 }) }
}
