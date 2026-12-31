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
        // The mark, shared by the app and the icon renderer.
        .target(name: "RashidBrand", swiftSettings: [.defaultIsolation(MainActor.self)]),
        .executableTarget(
            name: "Rashid",
            dependencies: ["RashidCore", "RashidBrand"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        // Draws the app icon and the brand files.
        .executableTarget(name: "RashidRender", dependencies: ["RashidBrand"], swiftSettings: [.defaultIsolation(MainActor.self)]),
        // Times the core and the drawing (scripts/perf.sh). Not in the app.
        .executableTarget(name: "RashidBench", dependencies: ["RashidCore"], swiftSettings: [.defaultIsolation(MainActor.self)]),
        .testTarget(name: "RashidCoreTests", dependencies: ["RashidCore"]),
        .testTarget(name: "RashidTests", dependencies: ["Rashid", "RashidCore"], swiftSettings: [.defaultIsolation(MainActor.self)]),
    ],
    swiftLanguageModes: [.v6]
)
