import Foundation
import HeraBase
import HeraGuide
import HeraLabs

public extension Biomarker {
    /// What the numbers on this value's page rest on, one line per link. The library names sources for the ranges and for the
    /// normal fluctuation; the explaining text has none, so each line says what it is for.
    var sources: [GuideSource] {
        var uses: [String: [LocalText]] = [:], order: [String] = []
        func add(_ address: String?, _ use: LocalText) {
            guard let address, address.hasPrefix("https://"), URL(string: address) != nil else { return }
            if uses[address] == nil { order.append(address) }
            uses[address, default: []].append(use)
        }
        if !ranges.isEmpty { add(source, LocalText("typical range", "typischer Bereich")) }
        add(optimal?.source, LocalText("best zone", "beste Zone"))
        add(variation?.source, LocalText("normal fluctuation", "übliche Schwankung"))
        return order.map { address in
            let publisher = LabPublisher.name(address), uses = uses[address] ?? []
            return GuideSource(LocalText(publisher.en + ": " + uses.map(\.en).joined(separator: ", "),
                                         publisher.de + ": " + uses.map(\.de).joined(separator: ", ")), address)
        }
    }
}

/// Who stands behind a link of the library.
enum LabPublisher {
    private static let hosts: [String: LocalText] = [
        "www.mhh.de": LocalText("Hannover Medical School", "Medizinische Hochschule Hannover"),
        "www.abim.org": LocalText("American Board of Internal Medicine", "American Board of Internal Medicine"),
        "www.amboss.com": LocalText("AMBOSS", "AMBOSS"),
        "academic.oup.com": LocalText("European Heart Journal", "European Heart Journal"),
        "kdigo.org": LocalText("Kidney guideline KDIGO", "Nierenleitlinie KDIGO"),
        "www.nice.org.uk": LocalText("British guideline NICE", "Britische Leitlinie NICE"),
        "www.acc.org": LocalText("American College of Cardiology", "American College of Cardiology"),
        "professional.heart.org": LocalText("American Heart Association", "American Heart Association"),
        "www.bfr.bund.de": LocalText("German Federal Institute for Risk Assessment", "Bundesinstitut für Risikobewertung"),
        "www.niddk.nih.gov": LocalText("National Institutes of Health, kidneys", "National Institutes of Health, Nieren"),
        "www.hepatitisc.uw.edu": LocalText("University of Washington", "University of Washington"),
        "www.mdcalc.com": LocalText("MDCalc", "MDCalc"),
        "pubmed.ncbi.nlm.nih.gov": LocalText("Study on PubMed", "Studie auf PubMed"),
        "pmc.ncbi.nlm.nih.gov": LocalText("Study on PubMed", "Studie auf PubMed"),
        "www.ncbi.nlm.nih.gov": LocalText("Study on PubMed", "Studie auf PubMed"),
        "doi.org": LocalText("Study", "Studie"),
        "www.eurekalert.org": LocalText("Press release on EurekAlert", "Pressemeldung auf EurekAlert"),
        // Ranges taken from a program library. The name says so, so that nobody takes it for a laboratory.
        "www.npmjs.com": LocalText("Free software package, not a medical source", "Freies Softwarepaket, keine medizinische Quelle"),
    ]

    /// An unknown page keeps the name of its site, so nothing looks more official than it is.
    static func name(_ address: String) -> LocalText {
        let host = URL(string: address)?.host() ?? address
        return hosts[host] ?? LocalText(host, host)
    }
}
