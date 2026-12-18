// swift-tools-version: 6.0
import PackageDescription

// UI-free app logic. macOS is listed only so `swift test` runs without a simulator.
let package = Package(
    name: "NoteCalCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "NoteCalCore", targets: ["NoteCalCore"])],
    targets: [
        .target(name: "NoteCalCore"),
        .testTarget(name: "NoteCalCoreTests", dependencies: ["NoteCalCore"], resources: [.copy("Fixtures")]),
    ]
)
