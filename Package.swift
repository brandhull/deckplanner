// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "DeckPlanner",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "DeckPlanner", path: "Sources/DeckPlanner")
    ]
)
