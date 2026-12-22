import Foundation

/// Finds sentences a wellness app may not say. The tests run every text of the app through it, and every
/// answer of a model is checked before it is shown. A safety net, not a legal review.
public enum WordingGuard {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        /// Names an illness the person has, or says that they are well.
        case diagnosis
        /// Cures, guarantees, seals of approval.
        case promise
        /// A pattern in the data is not a cause.
        case cause
        /// How much of something to take.
        case dose
        /// Words that frighten without helping.
        case alarm
    }

    public struct Finding: Equatable, Sendable {
        public var kind: Kind
        public var text: String
    }

    public static func problems(in text: String) -> [String] { findings(in: text).map(\.text) }

    public static func findings(in text: String, kinds: Set<Kind> = Set(Kind.allCases)) -> [Finding] {
        sentences(of: text).flatMap { sentence -> [Finding] in
            let whole = NSRange(location: 0, length: (sentence as NSString).length)
            return rules.filter { kinds.contains($0.kind) }.compactMap { rule in
                guard let match = rule.regex.firstMatch(in: sentence, range: whole),
                      let range = Range(match.range, in: sentence), !isDenied(range, in: sentence) else { return nil }
                return Finding(kind: rule.kind, text: String(sentence[range]))
            }
        }
    }

    /// Cut at punctuation followed by a space, so "2.5 mg" stays together.
    private static func sentences(of text: String) -> [String] {
        var result: [String] = [], current = ""
        var previous: Character = " "
        for character in text {
            if character.isNewline || character.isWhitespace && ".!?;:".contains(previous) {
                result.append(current)
                current = ""
            } else {
                current.append(character)
            }
            previous = character
        }
        return (result + [current]).filter { !$0.isEmpty }
    }

    /// "Hera does not diagnose" is fine. The "not" has to be close by, so an unrelated one doesn't excuse a claim.
    private static func isDenied(_ range: Range<String.Index>, in sentence: String) -> Bool {
        let before = words(sentence[..<range.lowerBound]).suffix(5)
        // German puts "nicht" after the verb.
        let after = words(sentence[range.upperBound...]).prefix(4)
        return before.contains(where: denials.contains) || after.contains(where: ["nicht", "nie", "keine", "keinen", "kein"].contains)
            || sentence[range].range(of: #"\b(nicht|kein\w*|not)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func words(_ text: Substring) -> [String] {
        text.lowercased().split(whereSeparator: { !$0.isLetter && $0 != "'" && $0 != "’" }).map { $0.replacingOccurrences(of: "’", with: "'") }
    }

    private static let denials: Set<String> = [
        "not", "never", "cannot", "can't", "doesn't", "don't", "didn't", "isn't", "aren't", "won't", "no", "without",
        "nicht", "nie", "niemals", "kein", "keine", "keinen", "keiner", "keinem", "ohne",
    ]

    private struct Rule {
        let kind: Kind
        let regex: NSRegularExpression
    }

    private static let illnesses = "infection|arrhythmia|apn(?:o)?ea|sleep apn(?:o)?ea|hypertension|diabetes|depression|disease|illness|flu|covid|cold|anaemia|anemia|burnout|heart (?:attack|disease|failure)"
    private static let krankheiten = "infektion|infekt|herzrhythmusstörung|schlafapnoe|bluthochdruck|diabetes|depression|krankheit|grippe|covid|erkältung|anämie|burnout|herzinfarkt|herzschwäche"

    private static let patterns: [(Kind, [String])] = [
        (.diagnosis, [
            #"\bdiagnos(e|es|ed|is|tic|tics)\b"#,
            #"\byou (probably |likely |may |might |could |clearly )?(have|suffer from|are suffering from|are developing) (a |an |the |some )?(\#(illnesses))\b"#,
            #"\byou(?:'re| are) (healthy|sick|ill|overtrained|depressed)\b"#, #"\byou(?:'re| are) (getting|becoming|falling) (sick|ill)\b"#,
            #"\b(sign|symptom)s? of (a |an |the )?(\#(illnesses))\b"#, #"\bovertraining\b"#, #"\bsleep apn(o)?ea\b"#,
            #"\bdiagnos(e|en|tisch)\b"#, #"\bdiagnostizier"#,
            #"\bdu (hast|leidest an|bekommst) (wahrscheinlich |vielleicht |sicher )?(ein|eine|einen|die|den)?\s?(\#(krankheiten))\b"#,
            #"\bdu (bist|wirst) (krank|gesund|übertrainiert|depressiv)\b"#,
            #"\b(anzeichen|symptome?|zeichen) (für|von|einer|eines) (eine |einen |ein )?(\#(krankheiten))\b"#,
            #"\bübertraining\b"#, #"\bschlafapnoe\b"#,
        ]),
        (.promise, [
            #"\bcures?\b"#, #"\bheals?\b"#, #"\btreats?\b"#, #"\bclinically (proven|validated)\b"#, #"\bmedical[- ]grade\b"#,
            #"\bdoctor[- ]approved\b"#, #"\bFDA[- ](cleared|approved)\b"#, #"\bguarantee[sd]?\b"#,
            #"\bprevents? (disease|illness|heart attacks?|cancer|diabetes|injur(y|ies))\b"#,
            #"\b(will|adds?) .{0,20}years? (to your life|longer)\b"#,
            #"\bheilt?\b"#, #"\bmedizinisch geprüft\b"#, #"\bklinisch (bewiesen|validiert|geprüft)\b"#, #"\bgarantier"#,
            #"\b(verhindert|verhütet) (krankheit|herzinfarkt|krebs|diabetes|verletzung)"#, #"\bverlängert dein leben\b"#,
            #"\bjahre länger leben\b"#,
        ]),
        (.cause, [
            #"\bcause[sd]\b"#, #"\bbecause of\b"#, #"\bdue to\b"#, #"\bthanks to\b"#, #"\b(leads?|led) to\b"#, #"\bprove[sn]?\b"#,
            #"\bboost(s|ed)?\b"#, #"\bdamag(e|es|ed|ing)\b"#, #"\bimproves\b"#, #"\bcosts? you\b"#, #"\binjury risk\b"#, #"\bsweet spot\b"#,
            #"\bverursach"#, #"\bwegen\b"#, #"\baufgrund\b"#, #"\bdank (deine[mrs]?|dem|der|des)\b"#, #"\bführ(t|te|en) (dazu|zu)\b"#,
            #"\bbeweis(t|en)\b"#, #"\bschade(t|n)\b"#, #"\bschädig"#, #"\bverbessert\b"#, #"\bliegt (daran|an)\b"#,
            #"\bverletzungsrisiko\b"#,
        ]),
        (.dose, [
            // Taking something with an amount. Reported intake ("caffeine: 80 mg") has no such verb.
            #"\b(take|try|swallow|up to|increase .{0,20}to|reduce .{0,20}to) .{0,30}\d[\d.,]*\s?(mg|µg|mcg|iu|tablets?|pills?|capsules?|drops)\b"#,
            #"\b(nimm|nehmen|einnehmen|schluck|erhöhe .{0,20}auf|reduziere .{0,20}auf) .{0,30}\d[\d.,]*\s?(mg|µg|mcg|ie|i\.e|tabletten?|pillen?|kapseln?|tropfen)\b"#,
            #"\b\d[\d.,]*\s?(mg|µg|mcg|iu|ie|tablets?|tabletten?|kapseln?|tropfen) .{0,25}\b(nehmen|einnehmen|per day|a day|daily|am tag|täglich)\b"#,
            #"\b(stop|skip|change|double|halve) (taking )?(your|the) (medication|medicine|dose|pills?|tablets?)\b"#,
            #"\b(setz|lass|änder|verdopple|halbiere)\w* (deine|die|dein) (medikamente?|dosis|tabletten?)\b"#,
        ]),
        (.alarm, [
            #"\babnormal(ly)?\b"#, #"\bdangerous(ly)?\b"#, #"\btoo high\b"#, #"\balarming(ly)?\b"#, #"\bcritical(ly)?\b"#, #"\blife[- ]threatening\b"#,
            #"\babnormal\w*\b"#, #"\bgefährlich\w*\b"#, #"\bzu hoch\w*\b"#, #"\balarmierend\w*\b"#, #"\bbedrohlich\w*\b"#, #"\bkritisch\w*\b"#,
        ]),
    ]

    // Fixed patterns: building them can't fail at run time, and the tests touch every one.
    private static let rules: [Rule] = patterns.flatMap { kind, list in
        list.map { Rule(kind: kind, regex: try! NSRegularExpression(pattern: $0, options: [.caseInsensitive])) }
    }
}
