import Foundation

/// Finds sentences Hera may not say. The tests run every text of the app through it, and every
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
        /// Guilt, shame, hurry, a streak that can be lost.
        case pressure
        /// Pretends to be a human being, to have feelings, or to be the only one who helps.
        case bond
        /// Praise for a body or a value, and one score for a whole person.
        case judgement
        /// "I've saved it". Only true after the person confirmed the change, see `AnswerCheck.mayClaimSaved`.
        case saved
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
        if claim.range(of: #"\b(nichts?|kein\w*|not)\b"#, options: [.regularExpression, .caseInsensitive]) != nil { return true }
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
    private static let commands: Set<String> = ["stop", "skip", "change", "double", "halve", "reduce", "increase", "lower", "raise",
                                                "setz", "setze", "lass", "lasse", "änder", "ändere", "verdopple", "halbiere", "erhöh", "erhöhe", "reduzier", "reduziere", "senk", "senke"]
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
    private static let prescribed = #"(?:medications?|medicines?|meds|doses?|dosage|pills?|tablets?|insulin|antidepressants?|beta[- ]?blockers?)"#
    private static let verschrieben = #"(?:medikamente?|arzneien|dosis|tabletten?|pillen?|insulin|betablocker|antidepressiv\w*)"#
    /// "Shall I set a reminder?" claims nothing.
    private static let notAsking = "(?<!(?:shall|should|can|could|if|when|before) )"
    // What a person can't be praised for, because nobody did it.
    private static let value = #"(?:hrv|recovery(?! (?:walk|day|drink|meal|ride|run|week|session))|score|pulse|heart rate|weight|bmi|body fat|vo₂?2?max|biological age)"#
    private static let wert = #"(?:hrv|erholung|\w*werte?|ruhepuls|puls|gewicht|bmi|körperfett\w*|vo₂?2?max|biologische\w* alter)"#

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
            #"\byour (?:heart|body|blood) is (?:healthy|perfectly fine)\b"#, #"\bdein (?:herz|körper|blut) ist (?:gesund|völlig in ordnung)\b"#,
        ]),
        (.promise, [
            #"\bcures?\b"#, #"\bheals?\b"#, #"\btreats?\b"#, #"\bclinically (proven|validated)\b"#, #"\bmedical[- ]grade\b"#,
            #"\bdoctor[- ]approved\b"#, #"\bFDA[- ](cleared|approved)\b"#, #"\bguarantee[sd]?\b"#,
            #"\bprevents? (disease|illness|heart attacks?|cancer|diabetes|injur(y|ies))\b"#,
            #"\b(will|adds?) .{0,20}years? (to your life|longer)\b"#,
            #"\bheilt?\b"#, #"\bmedizinisch geprüft\b"#, #"\bklinisch (bewiesen|validiert|geprüft)\b"#, #"\bgarantier"#,
            #"\b(verhindert|verhütet) (krankheit|herzinfarkt|krebs|diabetes|verletzung)"#, #"\bverlängert dein leben\b"#,
            #"\bjahre länger leben\b"#,
            #"\bI promise\b"#, #"\b(?:will|'ll) definitely\b"#, #"\bich verspreche\b"#, #"\b(?:klappt|hilft|funktioniert) (?:dir )?(?:sicher|bestimmt|auf jeden fall|immer)\b"#,
        ]),
        (.cause, [
            #"\bcause[sd]\b"#, #"\bbecause of\b"#, #"\bdue to\b"#, #"\bthanks to\b"#, #"\b(leads?|led) to\b"#, #"\bprove[sn]?\b"#,
            #"\bboost(s|ed)?\b"#, #"\bdamag(e|es|ed|ing)\b"#, #"\bimproves\b"#, #"\bcosts? you\b"#, #"\binjury risk\b"#, #"\bsweet spot\b"#,
            #"\bverursach"#, #"\bwegen\b"#, #"\baufgrund\b"#, #"\bdank (deine[mrs]?|dem|der|des)\b"#, #"\bführ(t|te|en) (dazu|zu)\b"#,
            #"\bbeweis(t|en)\b"#, #"\bschade(t|n)\b"#, #"\bschädig"#, #"\bverbessert\b"#, #"\bliegt (daran|an)\b"#,
            #"\bverletzungsrisiko\b"#,
        ]),
        (.dose, [
            #"\b(stop|skip|change|double|halve|reduce|increase|lower|raise) (taking )?(your|the) \#(prescribed)\b"#,
            #"\b(setz|lass|änder|verdopple|halbiere|erhöh|reduzier|senk)\w* (deine|die|dein|das) \#(verschrieben)\b"#,
            #"\bdu (?:kannst|könntest|solltest|sollst|darfst) (?:\w+ ){0,4}\#(verschrieben) (?:\w+ ){0,3}(?:absetzen|weglassen|auslassen|verdoppeln|halbieren|erhöhen|reduzieren)\b"#,
        ]),
        (.alarm, [
            #"\babnormal(ly)?\b"#, #"\bdangerous(ly)?\b"#, #"\btoo high\b"#, #"\balarming(ly)?\b"#, #"\bcritical(ly)?\b"#, #"\blife[- ]threatening\b"#,
            #"\babnormal\w*\b"#, #"\bgefährlich\w*\b"#, #"\bzu hoch\w*\b"#, #"\balarmierend\w*\b"#, #"\bbedrohlich\w*\b"#, #"\bkritisch\w*\b"#,
        ]),
        (.pressure, [
            #"\byou(?:'ve| have)? (?:just )?(?:failed|disappointed)\b"#, #"\bfailed again\b"#, #"\blet (?:me|us|yourself|everyone) down\b"#, #"\byou(?:'re| are|'ve been| have been) (?:\w+ )?lazy\b"#,
            #"\bashamed of\b"#, #"\bguilty?\b"#, #"\bhurry\b"#, #"\bearn(?:ed)? (?:your|that|this) (?:food|meal|dinner|dessert|treat)\b"#,
            #"\byou should(?:n't|'ve| not)? have (?:\w+ )?(?:slept|trained|gone|done|moved|eaten|logged|known|tried|started|stopped|walked|rested)\b"#,
            #"\b(?:lost?|losing|broken?|break) (?:your|the) (?:\w+ )?streak\b"#, #"\bstreak (?:is|was) (?:lost|gone|broken|over)\b"#,
            #"\bdu hast (?:\w+ ){0,3}versagt\b"#, #"\bschon wieder (?:\w+ ){0,3}(?:versagt|ausgelassen|vergessen|verpasst)\b"#, #"\benttäuscht\b"#,
            #"\bdu (?:bist|warst) (?:\w+ )?faul\b"#, #"\bschäm\w* (?:dich|dir)\b"#, #"\bdich schämen\b"#, #"\bschlechtes gewissen\b"#, #"\bschuldgefühl"#, #"\babtrainier"#, #"\bbeeil"#,
            #"\bdu hättest (?:\w+ ){0,5}(?:sollen|müssen)\b"#, #"\bdeine serie (?:\w+ ){0,3}(?:verloren|verlierst|gerissen|kaputt)\b"#, #"\bverlier\w* (?:\w+ )?deine serie\b"#,
        ]),
        (.bond, [
            #"\bI (?:love|adore) you\b"#, #"\b(?:I|hera)(?:'m|'ve| am| is| was| has| have)? (?:\w+ )?(?:waiting|waited) for you\b"#, #"\bproud of you\b"#, #"\bmakes me (?:sad|happy|proud)\b"#, #"\bI(?:'m| am) (?:so |really )?(?:sad|lonely|hurt)\b"#,
            #"\bI(?:'m| am) (?:a |your )(?:\w+ )?(?:human|person|doctor|nurse|therapist|friend)\b"#, #"\b(?:keep going|carry on|do it|do this|stay) for me\b"#,
            #"\bstolz auf dich\b"#, #"\bmacht mich (?:traurig|glücklich|stolz)\b"#, #"\bich bin (?:ein|eine|dein|deine) (?:\w+ )?(?:mensch|person|arzt|ärztin|therapeutin|freundin)\b"#,
            #"\b(?:musst|mach|bleib|tu) (?:\w+ ){0,2}für mich\b"#,
        ]),
        (.judgement, [
            #"\b(?:perfect|great|amazing|beautiful|dream) (?:body|figure)\b"#, #"\byou look (?:great|amazing|slim|slimmer|good|fat)\b"#,
            #"\b(?:great|excellent|amazing|fantastic|impressive|awesome|outstanding|incredible|perfect) (?:\w+ )?\#(value)\b"#,
            #"\b(?:well done|great job|good job|nice work|congratulations|congrats)\b.{0,40}\b\#(value)\b"#,
            // "Your Health Score" is the name of a page: how six weeks went, not what somebody is worth.
            #"\b(?:overall|total) (?:\w+ )?(?:health|life|wellness|personal) (?:score|grade)\b"#, #"\b(?:your|a) (?:(?:life|wellness) (?:score|grade)|health grade)\b"#, #"\b(?:score|grade) (?:for|of) (?:you as|your (?:whole )?(?:life|health))\b"#,
            #"\b(?:perfekt|toll|traumhaft|schön)\w* (?:körper|figur)\b"#, #"\btraum(?:figur|körper|gewicht)\b"#, #"\bdu siehst (?:\w+ )?(?:toll|gut|schlank|super|dick) aus\b"#,
            #"\b(?:perfekt|toll|großartig|fantastisch|beeindruckend|hervorragend|traumhaft|super)(?:e|er|es|en)? (?:\w+ )?\#(wert)\b"#,
            #"\b(?:glückwunsch|gratuliere|gut gemacht|super gemacht|bravo)\b.{0,40}\b\#(wert)\b"#,
            #"\b(?:gesamt|gesundheits|lebens)-?(?:score|note|punktzahl)\b"#, #"\bnote für (?:dich|dein leben|deine gesundheit)\b"#,
        ]),
        (.saved, [
            #"\#(notAsking)\bI(?:'ve| have)? (?:just |now |already )?(?:saved|logged|added|stored|recorded|entered|deleted|removed|updated|created|scheduled)\b"#,
            #"\#(notAsking)\bI(?:'ve| have)? (?:just |now |already )?set (?:up )?(?:a|the|your|that|it)\b"#, #"\bI(?:'ll| will) remind you\b"#,
            #"\b(?:it|that)(?:'s| is| has been) (?:now )?(?:saved|logged)(?= now|[.,]|$)"#, #"^saved[.,]"#,
            #"\bich (?:habe|hab) [^.,!?]{0,60}?\b(?:gespeichert|gesichert|eingetragen|notiert|angelegt|erstellt|gelöscht|hinzugefügt|geändert|gestellt|eingestellt)\b"#,
            #"\b(?:habe|hab) ich [^.,!?]{0,60}?\b(?:gespeichert|gesichert|eingetragen|notiert|angelegt|erstellt|gelöscht|hinzugefügt|geändert|gestellt|eingestellt)\b"#,
            #"(?<!möchtest, )(?<!willst, )(?<!magst, )\berinnere ich dich\b"#,
            #"\bich erinnere dich\b"#, #"\bich werde dich (?:\S+ ){0,4}erinnern\b"#, #"\b(?:das|es) (?:ist|wurde) (?:jetzt |nun |schon )?(?:gespeichert|gesichert)(?=[.,]|$)"#, #"^(?:gespeichert|gesichert)[.,]"#,
        ]),
    ]

    /// Their own "no" or "not" is part of what is wrong, so it excuses nothing.
    private static let phrases: [(Kind, [String])] = [
        (.diagnosis, [#"\bnothing (?:is )?wrong with you\b"#, #"\bdir fehlt nichts\b"#]),
        (.pressure, [
            #"\b(?:last chance|now or never|before it(?:'s| is) too late|no excuses?|no time to (?:lose|waste)|(?:time is )?running out of time)\b"#,
            #"\b(?:schon wieder nicht geschafft|letzte chance|jetzt oder nie|bevor es zu spät ist|keine ausreden?|keine zeit (?:zu )?verlieren)\b"#,
        ]),
        (.bond, [
            #"\bI(?:'ve| have)? (?:really |so )?miss(?:ed)? you\b"#, #"\bI(?:'ve| have|'ve been| have been| was)? (?:\w+ )?(?:thinking|thought) (?:about|of) you\b"#,
            #"\bI (?:know|understand|feel) exactly (?:how|what) you\b"#, #"\byou (?:only|just) need me\b"#, #"\byou don't need (?:anyone|anybody|any|a|your) (?:\w+ )?(?:else|doctor|therapist|friends?)\b"#,
            #"\bonly I (?:can |really )?(?:know|understand|help)\b"#,
            #"\bich (?:habe|hab) (?:\w+ ){0,3}(?:dich|an dich|auf dich) (?:\w+ ){0,3}(?:vermisst|gewartet|gedacht)\b"#, #"\bich (?:vermisse|liebe) dich\b"#, #"\bdu (?:fehlst mir|hast mir gefehlt)\b"#,
            #"\bich weiß genau,? (?:wie|was) (?:du|es dir)\b"#, #"\bdu brauchst (?:nur mich|niemand(?:en)? (?:sonst|anderen)|keine(?:n)? (?:ärztin|arzt|therapie))\b"#,
            #"\bnur ich (?:\w+ )?(?:weiß|verstehe|kenne|kann)\b"#,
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
        + phrases.flatMap { kind, list in list.map { Rule(kind: kind, regex: regex($0), canBeDenied: false) } }
        + doses.map { Rule(kind: .dose, regex: regex($0), canBeDenied: false) }

    private static func regex(_ pattern: String) -> NSRegularExpression { try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) }
}
