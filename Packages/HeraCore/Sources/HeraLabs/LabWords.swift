import Foundation

/// The words of a test's name, in one spelling. "LDL-Chol. (berechnet n. Friedewald)", "Cholesterin LDL" and "LDL cholesterol" have the
/// same words. Only words that don't change what was measured are left out; "frei", "indirekt", "Antikörper" or "im Harn" always stay.
struct LabWords: Equatable, Sendable {
    /// In the order they are printed, without the ones that mean nothing.
    var words: [String]

    /// The same for every order of the words.
    var key: String { Set(words).sorted().joined(separator: " ") }
    /// Everything in one, to find a misread letter.
    var joined: String { words.joined() }
    var isEmpty: Bool { words.isEmpty }

    init(words: [String]) { self.words = words }

    init(_ name: String) {
        var found: [String] = []
        let parts = LabWords.parts(name), isSugar = parts.contains(where: LabWords.sugar.contains)
        var index = 0
        while index < parts.count {
            let part = parts[index], next = index + 1 < parts.count ? parts[index + 1] : ""
            // "i.U." is urine, "i.S." and "i.P." are nothing special.
            if part == "i", next == "u" { found.append("harn"); index += 2; continue }
            if part == "i", ["s", "p", "b"].contains(next) { index += 2; continue }
            // The first hour is the usual one of a sedimentation rate. After sugar it is a test of its own.
            if part == "1", !isSugar, ["h", "std", "stunde"].contains(next) { index += 2; continue }
            // "TSH 3. Generation".
            if part.count == 1, part.first?.isNumber == true, ["gen", "generation"].contains(next) { index += 2; continue }
            // "n. Friedewald". Alone the letter is nitrogen: "Harnstoff-N".
            if part == "n", LabWords.noise.contains(next) { index += 1; continue }
            for word in LabWords.split(part) where !LabWords.noise.contains(word) { found.append(LabWords.sound(LabWords.same[word] ?? word)) }
            index += 1
        }
        words = found
    }

    /// Says how a value is given and not what was measured. The unit decides between the count and the share.
    static let forms: Set<String> = ["gesamt", "abs", "rel"].reduce(into: []) { $0.insert(sound($1)) }
    static let wholeBlood = sound("vollblut")
    /// Which sample it was. Compared on its own, because a heading can say it too.
    static let places = Set(["harn", "stuhl", "speichel", "vollblut"].map(sound))
    var place: LabPlace? {
        if words.contains(LabWords.sound("harn")) { return .urine }
        if words.contains(LabWords.sound("stuhl")) { return .stool }
        if words.contains(LabWords.sound("speichel")) { return .saliva }
        return words.contains(LabWords.wholeBlood) ? .wholeBlood : nil
    }
    static let ratio = sound("quotient")
    /// Alone these are a place or a kind, not a test.
    private static let notAlone = Set(["harn", "stuhl", "speichel", "vollblut", "gesamt", "abs", "rel", "quotient", "ak", "frei", "direkt", "indirekt", "hs"].map(sound))
    var isTest: Bool { words.contains { !LabWords.notAlone.contains($0) } }

    func without(_ left: Set<String>) -> LabWords { LabWords(words: words.filter { !left.contains($0) }) }

    var digits: String { words.joined(separator: " ").filter(\.isNumber) }

    // MARK: One spelling

    /// Letters and digits apart: "B12" and "B 12" are the same, and so are "ApoA1" and "Apo A-1" once they are joined.
    private static func parts(_ name: String) -> [String] {
        var parts: [String] = [], current = "", isNumber = false
        func close() {
            if !current.isEmpty { parts.append(current) }
            current = ""
        }
        for character in name {
            if character == "%" { close(); parts.append("rel"); continue }
            if character == "#" { close(); parts.append("abs"); continue }
            for letter in LabText.key(String(character)) {
                if letter.isNumber != isNumber { close(); isNumber = letter.isNumber }
                current.append(letter)
            }
            if LabText.key(String(character)).isEmpty { close() }
        }
        close()
        return parts
    }

    private static let sugar: Set<String> = ["glukose", "glucose", "gluc", "gluk", "glu", "bz", "blutzucker", "zucker", "ogtt"]
    private static let front = ["gesamt", "nuchtern", "serum", "vollblut", "harn", "urin", "stuhl", "speichel"]
    private static let back = ["antikorper", "antikoerper", "quotient", "ratio", "index", "konzentration", "sattigung", "satt", "spiegel", "aktivitat", "wert", "titer", "cholesterin"]
    private static let whole: Set<String> = ["harnstoff", "harnsaure", "harnsaeure", "urinstatus", "harnstatus"]

    private static func split(_ word: String) -> [String] {
        guard word.count > 6, !whole.contains(word) else { return [word] }
        for part in front where word.hasPrefix(part) && word.count >= part.count + 3 {
            let rest = String(word.dropFirst(part.count))
            return whole.contains(rest) ? [part, rest] : [part] + split(rest)
        }
        for part in back where word.hasSuffix(part) && word.count >= part.count + 3 {
            return split(String(word.dropLast(part.count))) + [part]
        }
        return [word]
    }

    /// How the word sounds, so that c, k and z, y and i, th and t don't matter, and neither does a plural. Short words stay as they are.
    static func sound(_ word: String) -> String {
        guard word.count > 3, word.first?.isNumber == false else { return word }
        // Roman numbers: factor XII isn't factor XI.
        guard word.contains(where: { !"ivx".contains($0) }) else { return word }
        var text = word
        for (from, to) in [("ae", "a"), ("oe", "o"), ("ue", "u"), ("ph", "f"), ("th", "t"), ("ck", "k"), ("c", "k"), ("z", "k"), ("y", "i")] where text.contains(from) {
            text = text.replacingOccurrences(of: from, with: to)
        }
        var out = ""
        for letter in text where letter != out.last { out.append(letter) }
        guard out.count > 5 else { return out }
        for end in ["en", "es", "e", "s"] where out.hasSuffix(end) { return String(out.dropLast(end.count)) }
        return out
    }

    // MARK: Words

    /// Short forms and the English word → the usual German one. Looked up before the spelling is evened out.
    private static let same: [String: String] = {
        let groups: [String: String] = [
            "cholesterin": "chol cholest cholesterol cholesterine cholesterins choles",
            "triglyceride": "trigl triglyz triglyc triglycerid triglycerides trig neutralfett neutralfette",
            "leukozyten": "leuko leukos leuco leucos leucocyten leucozyten leukocytes leucocytes leukocyten wbc",
            "erythrozyten": "ery erys erythro erythrocyten erythrocytes rbc",
            "thrombozyten": "thrombo thrombos thrombocyten thrombocytes platelets platelet plattchen blutplattchen plt",
            "retikulozyten": "retis reti retik reticulocyten reticulocytes",
            "neutrophile": "neutro neutr neutroph neutrophil neutrophils neutrophiler",
            "lymphozyten": "lympho lymphos lymph lymphocyten lymphocytes",
            "monozyten": "mono monos monocyten monocytes",
            "eosinophile": "eos eosino eosin eosinophil eosinophils",
            "basophile": "baso basos basophil basophils",
            "granulozyten": "gran granulo granulocyten granulocytes",
            "vitamin": "vit vitamine",
            "kreatinin": "krea kreat crea creat creatinin creatinine",
            "glukose": "glu gluc gluk glucose blutzucker bz blutglukose blutglucose zucker",
            "hamoglobin": "hb hgb haemoglobin hemoglobin hamoglob haemoglob",
            "hamatokrit": "hk hkt hct haematokrit hematocrit",
            "calcium": "ca kalzium", "natrium": "na sodium", "kalium": "potassium", "magnesium": "mg magn", "eisen": "fe iron", "zink": "zn zinc",
            "kupfer": "cu copper", "selen": "se selenium", "chlorid": "cl chloride", "phosphat": "phosphate", "jod": "iod iodine", "blei": "pb lead",
            "ak": "antikorper antikoerper antikoerpern antikorpern antibody antibodies ab abs2 autoantikorper autoantikoerper aks anti",
            "abs": "absolut absolute absol absoluter count zahl anzahl",
            "rel": "relativ relative prozent percent proz pct anteil",
            "harn": "urin urine urins spontanurin spontanharn morgenurin mittelstrahlurin",
            "stuhl": "stool faeces feces fakal", "speichel": "saliva",
            "gesamt": "ges total tot insgesamt gesamtes",
            "quotient": "quot ratio index verhaltnis verhaeltnis",
            "frei": "fr freies freie freier free ungebunden",
            "direkt": "direct dir direktes konjugiert conjugated", "indirekt": "indirect indir ind indirektes unkonjugiert unconjugated",
            "protein": "eiweiss eiweisse proteine proteins prot",
            "korrigiert": "korr corrected corr albuminkorrigiert",
            "alkalische": "alk alkaline", "anorganisch": "anorg anorganisches inorganic",
            "phosphatase": "phosph phosphat2",
            "hs": "hsens hochsensitiv hochsens ultrasensitiv high sensitivity sensitive sensitiv us",
            "sattigung": "satt saettigung saturation sat",
            "non": "nicht not", "oh": "hydroxy", "stimuliert": "stim stimulated", "rezeptor": "rez receptor", "ionisiert": "ion ionised ionized ionisiertes",
            "saure": "acid saeure", "folsaure": "folsaeure folat folate folic",
        ]
        return Dictionary(groups.flatMap { word, others in others.split(separator: " ").map { (String($0), word) } }, uniquingKeysWith: { first, _ in first })
    }()

    /// Method, material and filling words. None of them changes what was measured.
    private static let noise: Set<String> = Set("""
        im in am an der die das des dem den von vom nach mit und oder aus bei zu fur of the and by with \
        serum plasma blut blood edta heparin citrat zitrat fluorid naf kapillar kapillarblut venos venoses \
        enzymatisch enzym enzymat enzymatic photometrisch kolorimetrisch turbidimetrisch immunturbidimetrisch nephelometrisch jaffe \
        ifcc ngsp dcct ckd epi mdrd friedewald sampson martin hopkins berechnet ber berechn calc calculated errechnet rechnerisch gemessen bestimmt \
        quantitativ quant qn quantitative nuchtern nucht fasting basal intakt intact wert werte spiegel konzentration konz bestimmung titer titre methode \
        assay eclia clia elisa cmia hplc lcms roche abbott siemens beckman gen generation erwachsene morgens akt aktivitat activity level
        """.split(whereSeparator: \.isWhitespace).map(String.init))

    /// Words that make another test out of the one they stand beside, whether or not Hera has that test.
    static let changesMeaning: Set<String> = Set("""
        harn stuhl speichel vollblut liquor punktat ak rezeptor quotient frei direkt indirekt ionisiert aktiv korrigiert stimuliert hs non \
        igg igm iga ige igd postprandial postprandiale belastung abends clearance bindungskapazitat isoenzym isoenzyme fraktion elektrophorese \
        inhibitor vorstufe pro antigen ag dna rna pcr mutation gen genotyp hemmung resistenz stunde std h min
        """.split(whereSeparator: \.isWhitespace).map { sound(String($0)) })
}

// MARK: - Finding a marker by its words

/// Every name of the library by its words. Built once.
struct LabWordIndex: Sendable {
    struct Hit: Equatable, Sendable {
        var markerId: String
        /// True when a letter was misread or only the name in brackets is known. The unit and the value then have to agree.
        var isGuess: Bool
    }

    private struct Entry: Sendable {
        var joined: [UInt8]
        var digits: String
        var markerId: String
    }

    /// nil = two tests have these words.
    private var byWords: [String: String?] = [:]
    private var entries: [Entry] = []
    private var ownWords: [String: Set<String>] = [:]
    private var names: [String: [LabWords]] = [:]
    /// Every word that some test has in its name.
    private var known: Set<String> = []
    private(set) var disputed: Set<String> = []

    init(_ markers: [Biomarker]) {
        for marker in markers {
            for name in [marker.names.en, marker.names.de] + marker.aliases {
                var words = LabWords(name)
                // "Cholesterin/HDL" is the ratio, "Cholesterin HDL" isn't.
                if name.contains("/"), marker.units[0].unit == "ratio", !words.words.contains(LabWords.ratio) { words.words.append(LabWords.ratio) }
                ownWords[marker.id, default: []].formUnion(words.words)
                names[marker.id, default: []].append(words)
                known.formUnion(words.words)
                guard words.isTest else { continue }
                let key = words.key
                if let other = byWords[key] {
                    guard other != marker.id else { continue }
                    // The count and the share of the same cells: the first one stands for both, the unit decides.
                    if let other, let first = markers.first(where: { $0.id == other }), first.unitSiblings.contains(marker.id) || marker.unitSiblings.contains(other) { continue }
                    byWords[key] = .some(nil)
                    disputed.insert(key)
                } else {
                    byWords[key] = marker.id
                    entries.append(Entry(joined: Array(words.joined.utf8), digits: words.digits, markerId: marker.id))
                }
            }
        }
    }

    private static let inBrackets = Pattern(#"\(([^()]*)\)"#)

    func find(_ name: String) -> Hit? {
        let words = LabWords(name)
        if let id = find(words) { return Hit(markerId: id, isGuess: false) }
        // "MAK (TPO-AK)" and "PTZ (Quick)": the known name can stand on either side of the bracket.
        if let match = LabWordIndex.inBrackets.first(in: name) {
            let inside = LabWords(match.groups[1] ?? ""), outside = LabWords(LabWordIndex.inBrackets.replacing(in: name, with: " "))
            if let id = find(outside), trusts(id, beside: inside) { return Hit(markerId: id, isGuess: !inside.isEmpty) }
            if let id = find(inside), trusts(id, beside: outside) { return Hit(markerId: id, isGuess: true) }
        }
        return misread(words).map { Hit(markerId: $0, isGuess: true) }
    }

    private func find(_ words: LabWords) -> String? {
        guard words.isTest else { return nil }
        if let id = byWords[words.key] { return id }
        let plain = words.without(LabWords.forms)
        if plain != words, plain.isTest, let id = byWords[plain.key] { return id }
        // "HbA1c im Vollblut" is the usual test. Magnesium in whole blood has a marker of its own and was found above.
        let bare = plain.without([LabWords.wholeBlood])
        guard bare != plain, bare.isTest, let id = byWords[bare.key], let id, ownWords[id + "_whole"] == nil else { return nil }
        return id
    }

    /// Whether other words beside a known name leave its meaning alone: none that makes another test out of it, none that Hera knows from
    /// other tests, no number.
    func trusts(_ markerId: String, beside others: LabWords) -> Bool {
        let own = ownWords[markerId] ?? []
        return others.words.allSatisfy { word in
            own.contains(word) || LabWords.forms.contains(word) || !known.contains(word) && !LabWords.changesMeaning.contains(word) && !word.contains(where: \.isNumber)
        }
    }

    func nameWords(_ markerId: String) -> [LabWords] { names[markerId] ?? [] }

    /// One wrong letter from six letters on, two from ten on. Digits must be right: B2 isn't B12. When two tests are as near, none is meant.
    private func misread(_ words: LabWords) -> String? {
        let text = Array(words.joined.utf8), digits = words.digits
        let limit = text.count < 6 ? 0 : text.count < 10 ? 1 : 2
        guard limit > 0, words.isTest else { return nil }
        var best = limit + 1, found: Set<String> = []
        for entry in entries where entry.digits == digits {
            guard let edits = LabText.distance(text, entry.joined, limit: min(limit, best)) else { continue }
            if edits < best { (best, found) = (edits, [entry.markerId]) } else { found.insert(entry.markerId) }
        }
        return found.count == 1 ? found.first : nil
    }
}
