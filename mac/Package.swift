// swift-tools-version:5.5
// Swift 5.5-compatible on purpose: macOS 12 stops at Xcode 14.2 (Swift 5.7).
import PackageDescription

var targets: [Target] = [
    .target(name: "OmniViewCore"),
    .testTarget(name: "OmniViewCoreTests", dependencies: ["OmniViewCore"]),
]

#if os(macOS)
targets.append(.executableTarget(name: "OmniView", dependencies: ["OmniViewCore"]))
#endif

let package = Package(
    name: "OmniView",
    platforms: [.macOS(.v12)],
    targets: targets
)
