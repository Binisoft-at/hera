import Foundation
import HeraBase
import Testing
import TestClock
@testable import HeraLabs

@Suite struct LibraryTests {
    let library = LabLibrary.shared

    @Test func theFileIsComplete() {
        #expect(library.markers.count == 156)
        #expect(library.nameCount >= 998)
        for marker in library.markers {
            #expect(marker.units.first?.unit == marker.canonicalUnit && marker.units.first?.isCanonical == true, "\(marker.id)")
            #expect(marker.unit(marker.displayUnit) != nil, "\(marker.id)")
            #expect(marker.tips.count == 3, "\(marker.id)")
            for range in marker.ranges {
                #expect(range.low != nil || range.high != nil, "\(marker.id)")
                #expect(range.low ?? -.infinity < range.high ?? .infinity, "\(marker.id)")
            }
            if let zone = marker.optimal {
                #expect(zone.low != nil || zone.high != nil || zone.female != nil || zone.male != nil, "\(marker.id)")
                #expect(zone.low ?? -.infinity < zone.high ?? .infinity, "\(marker.id)")
            }
            for id in marker.related + marker.unitSiblings + [marker.mergeInto].compactMap({ $0 }) { #expect(library[id] != nil, "\(marker.id): \(id)") }
            for flag in marker.redFlags {
                for limit in [flag.low, flag.high].compactMap({ $0 }) { #expect(marker.plausible.contains(limit), "\(marker.id)") }
            }
            #expect(marker.kind != .derived || marker.formulaId != nil, "\(marker.id)")
        }
        #expect(Set(library.markers.filter(\.isPhenoAgeInput).map(\.id))
                == ["albumin", "creatinine", "glucose", "crp", "hs_crp", "lymphocytes_pct", "mcv", "rdw_cv", "alp", "leukocytes"])
        #expect(LabHistory.bioAgeMarkers.allSatisfy { library[$0] != nil })
    }

    @Test func noNameAndNoUnitMeansTwoThings() {
        var owner: [String: String] = [:]
        for marker in library.markers {
            for name in [marker.names.en, marker.names.de] + marker.aliases {
                let key = LabText.key(name)
                #expect(!key.isEmpty, "\(marker.id): \(name)")
                #expect(owner[key] == nil || owner[key] == marker.id, "\(name): \(owner[key] ?? "") and \(marker.id)")
                owner[key] = marker.id
                #expect(library.marker(named: name)?.id == marker.id)
            }
            var units: [String: LabUnit] = [:]
            for unit in marker.units {
                let key = LabUnitText.key(unit.unit)
                #expect(units[key].map { $0.factor == unit.factor && $0.offset == unit.offset } ?? true, "\(marker.id): \(unit.unit)")
                units[key] = unit
            }
        }
    }

    @Test func bothLanguagesAreComplete() {
        for marker in library.markers {
            var texts = [marker.names, marker.about, marker.importance] + marker.tips.flatMap { [$0.title, $0.text] }
            if let zone = marker.optimal { texts.append(zone.note) }
            for text in texts {
                #expect(!text.en.isEmpty && !text.de.isEmpty, "\(marker.id)")
            }
            #expect(marker.about.en != marker.about.de, "\(marker.id)")
            #expect(marker.importance.en != marker.importance.de, "\(marker.id)")
            for tip in marker.tips { #expect(!tip.symbol.isEmpty && tip.text.en != tip.text.de, "\(marker.id)") }
        }
        for category in LabCategory.allCases {
            #expect(!category.title.isEmpty && !category.symbol.isEmpty)
            // `other` is where a category from a newer file lands.
            #expect(library.markers.contains { $0.category == category } || category == .other, "\(category)")
        }
    }

    @Test func conversionThereAndBack() {
        for marker in library.markers {
            for unit in marker.units {
                for value in [0.001, 1, 37.5, 12_345] {
                    #expect(isClose(unit.toCanonical(unit.fromCanonical(value)), value, 1e-9), "\(marker.id) \(unit.unit)")
                }
            }
        }
    }

    @Test func conversionsOfTheSpec() {
        let vectors = Fixture.list("conversion")
        #expect(vectors.count == 18)
        for vector in vectors {
            let id = vector.text("id") ?? ""
            let value = library.canonical(vector.number("value") ?? .nan, unit: vector.text("unit") ?? "", of: id)
            #expect(isClose(value?.value, vector.number("canonical")), "\(id)")
            #expect(library[id]?.canonicalUnit == vector.text("canonicalUnit"))
        }
    }

    @Test func unitTraps() throws {
        func canonical(_ id: String, _ value: Double, _ unit: String) -> Double? { library.canonical(value, unit: unit, of: id)?.value }
        #expect(isClose(canonical("crp", 0.5, "mg/dl"), 5))
        #expect(isClose(canonical("insulin", 6, "pmol/L"), 1))
        #expect(isClose(canonical("hemoglobin", 0.6206, "mmol/l"), 10, 1e-3))
        #expect(isClose(canonical("d_dimer", 1, "mg/l DDU"), 2))
        #expect(isClose(canonical("d_dimer", 1, "mg/l"), 1))
        // The size of the particle differs from person to person, so there is no factor.
        #expect(canonical("lpa", 30, "mg/dl").map { _ in library.canonical(30, unit: "mg/dl", of: "lpa")?.markerId } == "lpa_mass")
        #expect(library["lpa"]?.units.count == 1)
        // G/l is a count, g/l a mass; upper and lower case don't matter within one marker.
        #expect(isClose(canonical("leukocytes", 6.2, "g/l"), 6.2))
        #expect(isClose(canonical("hemoglobin", 140, "G/L"), 140))
        #expect(isClose(canonical("ferritin", 85, "ng/ml"), 85))
        #expect(isClose(canonical("tsh", 1.85, "µIU/ml"), 1.85))
        // Same number, different marker.
        #expect(library.canonical(55, unit: "%", of: "neutrophils")?.markerId == "neutrophils_pct")
        let ureaRatio = try #require(canonical("urea", 2.144, "mg/dl")), bun = try #require(canonical("bun", 1, "mg/dl"))
        #expect(isClose(ureaRatio, bun, 1e-3))
        #expect(canonical("ferritin", 85, "mmol/l") == nil)
        #expect(canonical("ferritin", .nan, "ng/ml") == nil)
        #expect(canonical("nothing", 1, "g/l") == nil)
    }

    @Test(arguments: [
        ("x10^9/l", "10^9/l"), ("10*9/l", "10^9/l"), ("10E9/L", "10^9/l"), ("10⁹/l", "10^9/l"), ("x 10 hoch 9/l", "10^9/l"), ("10**9/L", "10^9/l"),
        ("Tsd./µl", "10^3/ul"), ("K/µL", "10^3/ul"), ("x10³/μl", "10^3/ul"), ("Mio/µl", "10^6/ul"), ("M/µL", "10^6/ul"), ("Zellen/µl", "/ul"),
        ("mg%", "mg/dl"), ("g%", "g/dl"), ("mg/100ml", "mg/dl"), ("mg/100 ml", "mg/dl"), ("IE/l", "u/l"), ("mIU/L", "mu/l"), ("µIU/ml", "uu/ml"),
        ("ml/min/1,73m²", "ml/min/1.73m2"), ("mL/min/1.73 m^2", "ml/min/1.73m2"), ("ml/min/{1.73_m2}", "ml/min/1.73m2"), ("mmol/mol Hb", "mmol/mol"),
        ("Vol%", "%"), ("Vol.-%", "%"), ("sek", "s"), ("Sec.", "s"), ("mm n.W.", "mm/h"), ("mm/1h", "mm/h"), ("[mg/dl]", "mg/dl"), ("mcg/dl", "ug/dl"),
        ("µm³", "fl"), ("pg/Zelle", "pg"), ("INR", "ratio"), ("", ""),
    ]) func unitKeys(printed: String, key: String) { #expect(LabUnitText.key(printed) == key, "\(printed)") }

    @Test(arguments: [("Hämoglobin A1c", "hamoglobina1c"), ("γ-GT", "ggt"), ("Neutrophile %", "neutrophilepct"), ("Neutrophile #", "neutrophileabs"),
                      ("β₂-Mikroglobulin", "b2mikroglobulin"), ("Haptoglobin…", "haptoglobin"), ("Weißes", "weisses"), ("", "")])
    func nameKeys(name: String, key: String) { #expect(LabText.key(name) == key) }

    // MARK: Search

    @Test func searchFindsEveryNameFirst() {
        for marker in library.markers {
            for name in [marker.names.en, marker.names.de] + marker.aliases { #expect(library.search(name).first?.id == marker.id, "\(name)") }
        }
    }

    @Test func searchIsForgiving() {
        #expect(library.search("chol").contains { $0.id == "total_cholesterol" })
        #expect(library.search("cholesterin ldl").first?.id == "ldl")
        #expect(library.search("ferittin").first?.id == "ferritin")
        #expect(library.search("schilddrüse").allSatisfy { !$0.name.isEmpty })
        #expect(library.search("ZZZZZZZZ").isEmpty)
        #expect(library.search("  ").count == library.markers.count)
        #expect(library.search("", includingBody: false).allSatisfy { $0.isMeasuredInLab })
        #expect(library.search("🙂").count == library.markers.count)
    }

    @Test func searchFeelsInstant() {
        let clock = WorkClock()
        _ = library.search("warm up")
        let time = clock.measure { for text in ["c", "ch", "cho", "chol", "ferittin", "vitamin d3", "zzzzzzzzzz", "blood pressure", ""] { _ = library.search(text) } }
        // Nine searches in a debug build. A keystroke on a phone in release is far below one frame.
        #expect(time < .milliseconds(900))
    }

    @Test func suggestionsAreCloseButNeverForShortNames() {
        #expect(library.suggestions(for: "Feritin").first?.id == "ferritin")
        #expect(library.suggestions(for: "Gerinnung (Quick)").map(\.id) == ["quick"])
        #expect(library.suggestions(for: "GOP").isEmpty)
        #expect(library.suggestions(for: "").isEmpty)
        #expect(library.suggestions(for: "Pankreas-Amylase").isEmpty)
        #expect(library.suggestions(for: "Natriom").count <= 3)
    }

    @Test func sectionsFollowTheLanguage() {
        let english = library.sections()
        #expect(english.reduce(0) { $0 + $1.markers.count } == library.markers.count)
        #expect(english.map(\.letter) == english.map(\.letter).sorted())
        #expect(Set(english.map(\.letter)).count == english.count)
        HeraLanguage.$forced.withValue(true) {
            #expect(library.sections().first { $0.letter == "H" }?.markers.contains { $0.id == "uric_acid" } == true)
            #expect(library.sections().map(\.letter).allSatisfy { $0.count == 1 })
        }
    }

    @Test func personalNamesWinAndDoNotLeak() {
        let own = library.adding(personalNames: ["Pankreas-Amylase": "lipase", "Kalium": "sodium", "": "sodium", "X": "unknown_marker"])
        #expect(own.marker(named: "pankreas amylase")?.id == "lipase")
        #expect(own.marker(named: "Kalium")?.id == "sodium")
        #expect(own.marker(named: "X") == nil)
        #expect(library.marker(named: "Kalium")?.id == "potassium")
        #expect(library.marker(named: "Pankreas-Amylase") == nil)
    }

    // MARK: Damaged files

    @Test func damagedFilesGiveAnEmptyOrSmallerLibrary() {
        #expect(LabLibrary(contentsOf: nil).isEmpty)
        #expect(LabLibrary(contentsOf: URL(fileURLWithPath: "/nowhere/x.json")).isEmpty)
        #expect(LabLibrary(data: Data("not json".utf8)).isEmpty)
        let one = #"{"id":"a","name_en":"A","units":[{"unit":"g/L","factorToCanonical":1}],"canonicalUnit":"g/L","category":"new kind","future":1}"#
        let noUnit = #"{"id":"b","name_en":"B","units":[]}"#
        let library = LabLibrary(data: Data("[\(one),\(noUnit),7,null,{},\(one)]".utf8))
        #expect(library.markers.map(\.id) == ["a"])
        #expect(library.markers.first?.names.de == "A")
        #expect(library.markers.first?.optimal == nil)
        let empty = LabLibrary(markers: [])
        #expect(empty.search("x").isEmpty && empty.sections().isEmpty && empty.suggestions(for: "Kalium").isEmpty)
        #expect(LabReportParser(library: empty, person: person(), today: today).draft(lines: ["Kalium 4,2 mmol/l"]).rows.first?.result.markerId == nil)
        #expect(LabStatusEngine(library: empty, person: person()).status(of: result("potassium", 4, "mmol/l"), on: sampleDay)?.source == LabStatus.RangeSource.none)
    }

    @Test func buildsItsIndexQuickly() {
        let time = WorkClock().measure { _ = LabLibrary(markers: library.markers) }
        #expect(time < .milliseconds(1500))
    }
}
