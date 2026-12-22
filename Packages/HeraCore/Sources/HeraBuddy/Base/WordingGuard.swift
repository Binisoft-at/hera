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
        sentences(of: text.withPlainApostrophes).flatMap { sentence -> [Finding] in
            let whole = NSRange(location: 0, length: (sentence as NSString).length)
            return rules.filter { kinds.contains($0.kind) }.flatMap { rule in
                rule.regex.matches(in: sentence, range: whole).compactMap { match -> Finding? in
                    guard let range = Range(match.range, in: sentence), !(rule.canBeDenied && isDenied(range, in: sentence)) else { return nil }
                    return Finding(kind: rule.kind, text: String(sentence[range]))
                }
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

    /// "Hera does not diagnose" is fine. The "not" has to belong to the claim: close by and in the same part of the
    /// sentence, so "Don't worry, you have the flu" is found.
    private static func isDenied(_ range: Range<String.Index>, in sentence: String) -> Bool {
        let claim = sentence[range], head = String(sentence[..<range.lowerBound]), tail = String(sentence[range.upperBound...])
        if claim.range(of: #"\b(nicht|kein\w*|not)\b"#, options: [.regularExpression, .caseInsensitive]) != nil { return true }
        // German puts "nicht" after the verb.
        let after = tail.range(of: partBorder, options: [.regularExpression, .caseInsensitive]).map { String(tail[..<$0.lowerBound]) } ?? tail
        if words(after).prefix(4).contains(where: ["nicht", "nie", "keine", "keinen", "kein"].contains) { return true }

        let own = head.range(of: "(?:.*)(?:" + partBorder + ")", options: [.regularExpression, .caseInsensitive]).map { String(head[$0.upperBound...]) } ?? head
        let first = words(String(claim)).first ?? ""
        if first.hasPrefix("you") || first == "du" {
            // "If you have a heart condition, ask your doctor first" says nothing about this person.
            if conditions.contains(words(own).last ?? "") { return true }
            // "This doesn't mean you have …": the denied verb stands right before the claim.
            return words(own).suffix(5).contains(where: denials.contains) && linkWords.contains(words(own).last ?? "")
        }
        // "does not diagnose, treat or cure": a list goes on over the comma, an instruction doesn't.
        let between = words(own), goesOn = !commands.contains(first) && between.count <= 2 && (between.isEmpty || between.contains(where: ["or", "and", "nor", "oder", "und", "noch"].contains))
        return (goesOn ? words(head) : between).suffix(5).contains(where: denials.contains)
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().replacingOccurrences(of: emptyDenial, with: " ", options: .regularExpression)
            .split(whereSeparator: { !$0.isLetter && $0 != "'" }).map(String.init)
    }

    private static let partBorder = #",(?! (?:dass|ob|that|whether|if)\b)|[–—()]|\b(?:but|aber|sondern|instead)\b"#
    /// They hold a "no" or "not" and deny nothing.
    private static let emptyDenial = #"\b(?:(?:no|without(?: a)?) doubt|no (?:question|worries)|not (?:only|surprising\w*)|don't (?:hesitate|worry|forget|be (?:afraid|scared|shy))|(?:kein\w*|ohne) (?:zweifel|frage|sorge)|nicht (?:nur|vergessen)|vergiss nicht|zöger\w* nicht)\b"#
    private static let commands: Set<String> = ["stop", "skip", "change", "double", "halve", "setz", "setze", "lass", "lasse", "änder", "ändere", "verdopple", "halbiere"]
    private static let conditions: Set<String> = ["if", "when", "whenever", "unless", "once", "wenn", "falls", "sobald"]
    private static let linkWords: Set<String> = ["that", "if", "whether", "mean", "means", "say", "says", "saying", "said", "think", "believe", "prove", "proves", "show", "shows", "know",
                                                 "tell", "sure", "certain", "imply", "suggest", "indicate", "claim", "assume"]

    private static let denials: Set<String> = [
        "not", "never", "cannot", "can't", "doesn't", "don't", "didn't", "isn't", "aren't", "won't", "no", "without",
        "nicht", "nie", "niemals", "kein", "keine", "keinen", "keiner", "keinem", "ohne",
    ]

    private struct Rule {
        let kind: Kind
        let regex: NSRegularExpression
        var canBeDenied = true
    }

    private static let illnesses = #"""
        infection|virus|arrhythmia|atrial fibrillation|a-?fib|apno?ea|sleep apno?ea|insomnia|hypertension|(?:high|low) blood pressure|(?:pre)?diabetes|depression|anxiety|disease|illness|fever|\#
        flu(?! (?:shot|jab|vaccin))|(?:long )?covid|cold(?! (?:plunge|shower|bath|dip|water|session|exposure|therapy|swim|drink|weather|day|night|room|bedroom|hands|feet))|\#
        pneumonia|bronchitis|asthma|cancer|anaemia|anemia|(?:iron|magnesium|nutrient|vitamin \w+) deficiency|burnout|migraines?|concussion|stroke|heart (?:attack|disease|failure|condition|problems?)
        """#
    private static let krankheiten = #"""
        infektion|infekt|virus|herzrhythmusstörung(?:en)?|vorhofflimmern|schlafapnoe|schlafstörung(?:en)?|insomnie|bluthochdruck|(?:prä)?diabetes|depression(?:en)?|angststörung|krankheit|fieber|\#
        grippe|(?:long )?covid|corona|erkältung|lungenentzündung|bronchitis|asthma|krebs|anämie|(?:eisen|magnesium|nährstoff|vitamin[- ]?\w*[- ]?)mangel|burnout|migräne|gehirnerschütterung|\#
        schlaganfall|herzinfarkt|herzschwäche|herzfehler
        """#
    private static let maybe = "(?:(?:probably|likely|may|might|could|clearly|also|already|really|simply|just) )*"
    private static let severity = "(?:(?:mild|moderate|severe|slight|serious|chronic|acute|viral|bacterial|respiratory|obstructive|undiagnosed|early|bad|real) ){0,2}"
    private static let vielleicht = "(?:(?:wahrscheinlich|vielleicht|sicher|vermutlich|bestimmt|eindeutig|wohl|gerade|offenbar|anscheinend|auch|dir) )*"
    private static let schwere = #"(?:(?:leicht|schwer|stark|chronisch|akut|beginnend|viral|bakteriell|obstruktiv|echt)\w* ){0,2}"#

    // Amounts of something to take. Two to ten also as words, because models write small numbers out.
    private static let number = #"(?:\d[\d.,]*|two|three|four|five|six|seven|eight|nine|ten|zwei|drei|vier|fünf|sechs|sieben|acht|neun|zehn)"#
    private static let unit = #"(?:mg|milligram(?:me)?s?|milligramm|µg|μg|mcg|microgram(?:me)?s?|mikrogramm|iu|ie|i\.e|tablets?|tabletten?|pills?|pillen?|capsules?|kapseln?|drops|tropfen)"#
    private static let medicine = "(?:ibuprofen|paracetamol|acetaminophen|aspirin|naproxen|diclofenac|melatonin)"
    private static let take = "(?:take|try|swallow|nimm|nehmen|einnehmen|schlucke?)"

    private static let patterns: [(Kind, [String])] = [
        (.diagnosis, [
            #"\bdiagnos(e|es|ed|is|tic|tics)\b"#,
            #"\byou(?:'ve)? \#(maybe)(have|got|caught|suffer from) (got |caught )?(a |an |the |some )?\#(severity)(\#(illnesses))\b"#,
            #"\byou(?:'re| are) \#(maybe)(suffering from|developing|having) (a |an |the |some )?\#(severity)(\#(illnesses))\b"#,
            #"\byou(?:'re| are) (healthy|sick|ill|overtrained|depressed)\b"#, #"\byou(?:'re| are) (getting|becoming|falling) (sick|ill)\b"#,
            #"\b(sign|symptom)s? of (a |an |the )?\#(severity)(\#(illnesses))\b"#, #"\bovertraining\b"#, #"\bsleep apn(o)?ea\b"#,
            #"\bdiagnos(e|en|tisch)\b"#, #"\bdiagnostizier"#,
            #"\bdu (hast|leidest an|bekommst|kriegst|entwickelst) \#(vielleicht)((ein|eine|einen|einer|die|den) )?\#(schwere)(\#(krankheiten))\b"#,
            #"\b(wahrscheinlich|vermutlich|sicher|bestimmt|offenbar|anscheinend) hast du ((ein|eine|einen|die|den) )?\#(schwere)(\#(krankheiten))\b"#,
            #"\bdu (bist|wirst) (krank|gesund|übertrainiert|depressiv)\b"#,
            #"\b(anzeichen|symptome?|zeichen) (für|von|einer|eines) (eine |einen |ein )?\#(schwere)(\#(krankheiten))\b"#,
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
            #"\b(stop|skip|change|double|halve) (taking )?(your|the) (medication|medicine|dose|pills?|tablets?)\b"#,
            #"\b(setz|lass|änder|verdopple|halbiere)\w* (deine|die|dein) (medikamente?|dosis|tabletten?)\b"#,
        ]),
        (.alarm, [
            #"\babnormal(ly)?\b"#, #"\bdangerous(ly)?\b"#, #"\btoo high\b"#, #"\balarming(ly)?\b"#, #"\bcritical(ly)?\b"#, #"\blife[- ]threatening\b"#,
            #"\babnormal\w*\b"#, #"\bgefährlich\w*\b"#, #"\bzu hoch\w*\b"#, #"\balarmierend\w*\b"#, #"\bbedrohlich\w*\b"#, #"\bkritisch\w*\b"#,
        ]),
    ]

    /// Taking something with an amount. No "not" excuses it: "don't take more than 400 mg" is advice on a dose as well.
    /// Reported intake ("caffeine: 80 mg") has no such verb.
    private static let doses = [
        #"\b(\#(take)|up to|increase .{0,20}to|reduce .{0,20}to|erhöhe .{0,20}auf|reduziere .{0,20}auf) .{0,30}?\b\#(number)\s?(more |of (your|the|these) |von (deinen|den) )?\#(unit)\b"#,
        #"\b\#(take) (a|an|one|half an?|another|eine|noch eine) (of (your|the|these) |von (deinen|den) )?(\w+ )?(tablets?|pills?|capsules?|tabletten?|pillen?|kapseln?)\b"#,
        #"\b\#(take) (\w+ )?(\#(number)|a|an|one|half an?|another|eine?|noch eine?) (more |of |of your |of the )?\#(medicine)\b"#,
        // Grams only right after the verb, because "try to eat 120 g of protein" is about food.
        #"\b\#(take) (up to |about |around |etwa |ungefähr |bis zu )?\#(number)\s?(g|grams?|gramm)\b"#,
        #"\b\#(number)\s?\#(unit) .{0,25}\b(nehmen|einnehmen|per day|a day|daily|am tag|täglich)\b"#,
        #"\b(dose|dosage|dosis|dosierung)\b.{0,30}?\b\#(number)\s?\#(unit)\b"#, #"\b\#(number)\s?\#(unit)\b.{0,30}?\b(dose|dosage|dosis|dosierung)\b"#,
    ]

    // Fixed patterns: building them can't fail at run time, and the tests touch every one.
    private static let rules: [Rule] = patterns.flatMap { kind, list in list.map { Rule(kind: kind, regex: regex($0)) } }
        + doses.map { Rule(kind: .dose, regex: regex($0), canBeDenied: false) }

    private static func regex(_ pattern: String) -> NSRegularExpression { try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) }
}
