// swift-tools-version: 6.0
import PackageDescription

// HeraCore: all of Hera's logic that doesn't need Apple frameworks (Foundation only).
// Tested with Swift Testing on Linux in CI, so keep UIKit/SwiftUI/SwiftData out of here.
let package = Package(
    name: "HeraCore",
    platforms: [.iOS("26.0"), .macOS("26.0"), .watchOS("26.0")],
    products: [
        .library(name: "HeraCore", targets: ["HeraCore"]),
    ],
    dependencies: [
        .package(path: "../../Vendor/BinisoftKit"),
    ],
    targets: [
        .target(
            name: "HeraCore",
            dependencies: [.product(name: "BinisoftKitCore", package: "BinisoftKit")]
        ),
        .testTarget(name: "HeraCoreTests", dependencies: ["HeraCore"]),
    ],
    swiftLanguageModes: [.v5]
)
