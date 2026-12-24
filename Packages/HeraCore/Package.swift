// swift-tools-version: 6.0
import PackageDescription

// HeraCore: all of Hera's logic that doesn't need Apple frameworks (Foundation only).
// Tested with Swift Testing on Linux in CI, so keep UIKit/SwiftUI/SwiftData/HealthKit out of here.
// One small module per topic; `import HeraCore` brings them all.
let package = Package(
    name: "HeraCore",
    platforms: [.iOS("26.0"), .macOS("26.0"), .watchOS("26.0")],
    products: [
        .library(name: "HeraCore", targets: ["HeraCore"]),
    ],
    dependencies: [
        .package(path: "../../Vendor/BinisoftKit"),
        .package(path: "../SerenaCore"),
    ],
    targets: [
        // Days, metrics, inputs, score results, statistics, language.
        .target(name: "HeraBase", dependencies: [.product(name: "BinisoftKitCore", package: "BinisoftKit")]),
        // Strain, zones, training load, muscles.
        .target(name: "HeraLoad", dependencies: ["HeraBase"]),
        // Baselines, Recovery, Stress, Energy, body signals.
        .target(name: "HeraReadiness", dependencies: ["HeraBase"]),
        // Sleep (Serena's engine), sleep need and bank, nutrition, caffeine.
        .target(name: "HeraSleep", dependencies: ["HeraBase", .product(name: "SerenaCore", package: "SerenaCore")]),
        // Biological age.
        .target(name: "HeraBio", dependencies: ["HeraBase"], resources: [.process("Resources")]),
        // Lab reports and biomarkers.
        .target(name: "HeraLabs", dependencies: ["HeraBase", .product(name: "BinisoftKitCore", package: "BinisoftKit")],
                resources: [.process("Resources")]),
        // Journal factors and what they do to the scores.
        .target(name: "HeraJournal", dependencies: ["HeraBase"]),
        // Programs, goals and experiments, and the file another AI writes for them.
        .target(name: "HeraPrograms", dependencies: ["HeraBase", .product(name: "BinisoftKitCore", package: "BinisoftKit")]),
        // The buddy: facts, wording, checks, Claude's wire format.
        .target(name: "HeraBuddy", dependencies: ["HeraBase"]),
        // What every number means and how to improve it.
        .target(name: "HeraGuide", dependencies: ["HeraBase"]),
        // Keys and parcels for sharing with people.
        .target(name: "CircleCore"),
        // Puts the modules together.
        .target(name: "HeraCore", dependencies: [
            "HeraBase", "HeraLoad", "HeraReadiness", "HeraSleep", "HeraBio", "HeraLabs", "HeraJournal",
            "HeraPrograms", "HeraBuddy", "HeraGuide", "CircleCore",
            .product(name: "BinisoftKitCore", package: "BinisoftKit"),
            .product(name: "SerenaCore", package: "SerenaCore"),
        ]),
        // Measures computing time for the speed limits in the tests.
        .target(name: "TestClock", path: "Tests/Support"),
        .testTarget(name: "CircleCoreTests", dependencies: ["CircleCore"]),
        .testTarget(name: "HeraBaseTests", dependencies: ["HeraBase"]),
        .testTarget(name: "HeraLoadTests", dependencies: ["HeraLoad", "TestClock"], resources: [.copy("Fixtures")]),
        .testTarget(name: "HeraReadinessTests", dependencies: ["HeraReadiness", "TestClock"], resources: [.copy("Fixtures")]),
        .testTarget(name: "HeraSleepTests", dependencies: ["HeraSleep", "TestClock"], resources: [.copy("Fixtures")]),
        .testTarget(name: "HeraBioTests", dependencies: ["HeraBio"], resources: [.copy("Fixtures")]),
        .testTarget(name: "HeraLabsTests", dependencies: ["HeraLabs", "TestClock"], resources: [.copy("Fixtures")]),
        .testTarget(name: "HeraJournalTests", dependencies: ["HeraJournal", "TestClock"], resources: [.copy("Fixtures")]),
        .testTarget(name: "HeraProgramsTests", dependencies: ["HeraPrograms", "TestClock"], resources: [.copy("Fixtures")]),
        .testTarget(name: "HeraBuddyTests", dependencies: ["HeraBuddy"], resources: [.copy("Fixtures")]),
        .testTarget(name: "HeraGuideTests", dependencies: ["HeraGuide"]),
        .testTarget(name: "HeraCoreTests", dependencies: ["HeraCore"]),
    ],
    swiftLanguageModes: [.v5]
)
