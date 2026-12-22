// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Clipnest",
    platforms: [.macOS(.v14)],
    targets: [
        // Everything that decides or stores something. No windows in here.
        .target(name: "ClipCore"),
        // The app: windows, shortcut, pasting.
        .executableTarget(name: "Clipnest", dependencies: ["ClipCore"]),
        // Automatic checks: `swift run Checks`. A plain program, so it runs without Xcode.
        .executableTarget(name: "Checks", dependencies: ["ClipCore"]),
    ],
    swiftLanguageModes: [.v5]
)
