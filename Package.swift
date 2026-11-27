// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Pasta",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "PastaCore",
            path: "Sources/PastaCore",
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .executableTarget(
            name: "Pasta",
            dependencies: ["PastaCore"],
            path: "Sources/Pasta"
        ),
        .executableTarget(
            name: "PastaChecks",
            dependencies: ["PastaCore"],
            path: "Sources/PastaChecks"
        ),
    ]
)
