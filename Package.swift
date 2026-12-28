// swift-tools-version:5.9
import PackageDescription

var targets: [Target] = [
    .target(name: "AnmiteTouchCore"),
    .testTarget(name: "AnmiteTouchCoreTests", dependencies: ["AnmiteTouchCore"], resources: [.copy("Recordings")]),
]
#if os(macOS)
targets.append(.executableTarget(name: "AnmiteTouch", dependencies: ["AnmiteTouchCore"]))
#endif

let package = Package(
    name: "AnmiteTouch",
    defaultLocalization: "de",
    platforms: [.macOS(.v14)],
    targets: targets
)
