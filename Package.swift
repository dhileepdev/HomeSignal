// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "HomeSignal",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(
            name: "HomeSignal",
            swiftSettings: [.defaultIsolation(MainActor.self)],
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
    ]
)
