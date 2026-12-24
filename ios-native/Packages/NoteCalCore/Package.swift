// swift-tools-version: 6.0
import PackageDescription

// macOS is listed only so `swift test` runs without a simulator.
let package = Package(
    name: "NoteCalCore",
    platforms: [.iOS("26.0"), .macOS(.v14)],
    products: [
        .library(name: "NoteCalCore", targets: ["NoteCalCore"]),
        .library(name: "NoteCalKit", targets: ["NoteCalKit"]),
    ],
    dependencies: [
        .package(url: "https://github.com/supabase/supabase-swift", from: "2.55.9"),
        .package(url: "https://github.com/RevenueCat/purchases-ios-spm", from: "5.113.0"),
        .package(url: "https://github.com/google/GoogleSignIn-iOS", from: "10.1.0"),
        .package(url: "https://github.com/Tencent/MMKV", from: "2.5.0"),
    ],
    targets: [
        .target(name: "NoteCalCore", resources: [.process("Resources")]),
        .target(name: "NoteCalKit", dependencies: [
            "NoteCalCore",
            .product(name: "Supabase", package: "supabase-swift"),
            .product(name: "RevenueCat", package: "purchases-ios-spm"),
            .product(name: "GoogleSignIn", package: "GoogleSignIn-iOS"),
            .product(name: "MMKV", package: "MMKV"),
        ]),
        .testTarget(name: "NoteCalCoreTests", dependencies: ["NoteCalCore"], resources: [.copy("Fixtures")]),
        .testTarget(name: "NoteCalKitTests", dependencies: ["NoteCalKit"]),
    ]
)
