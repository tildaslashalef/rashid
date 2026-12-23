// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Rashid",
    platforms: [.macOS(.v26)],
    targets: [
        // The terminal state library, built by scripts/vt.sh.
        .binaryTarget(name: "GhosttyVt", path: "Vendor/ghostty-vt.xcframework"),
        // UAX #9, vendored (Apache 2.0). SheenBidi.c includes every other file.
        .target(
            name: "CSheenBidi",
            exclude: ["LICENSE", "NOTICE"],
            sources: ["Source/SheenBidi.c"],
            cSettings: [.define("SB_CONFIG_UNITY"), .headerSearchPath("Source")]
        ),
        // fork and exec, which Swift cannot do safely.
        .target(name: "CPty"),
        // The terminal session and the Arabic layer. No views.
        .target(name: "RashidCore", dependencies: ["GhosttyVt", "CSheenBidi", "CPty"]),
        .testTarget(name: "RashidCoreTests", dependencies: ["RashidCore"]),
    ],
    swiftLanguageModes: [.v6]
)
