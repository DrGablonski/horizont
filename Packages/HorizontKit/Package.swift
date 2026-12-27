// swift-tools-version: 5.9
// HorizontKit: geteilte Basis (API-Modelle, HTTP-Client, Keychain) für
// apple/ (macOS), ipad/ (iPadOS) und iphone/ (iOS). HorizontUI: das gemeinsame
// Design von iPhone und iPad (unter Linux und macOS leer). Deployment-Ziele
// entsprechen den Werten in den jeweiligen project.yml Dateien.
import PackageDescription

let package = Package(
    name: "HorizontKit",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "HorizontKit", targets: ["HorizontKit"]),
        .library(name: "HorizontUI", targets: ["HorizontUI"])
    ],
    targets: [
        .target(name: "HorizontKit"),
        .target(
            name: "HorizontUI", dependencies: ["HorizontKit"],
            resources: [.process("Resources")]),
        // Logik- und API-Tests; laufen per `swift test` auch unter Linux.
        // Die API-Tests sprechen den Mock-Server aus tests/apple/mock_server.py
        // an (HORIZONT_MOCK_URL) und werden ohne ihn übersprungen.
        .testTarget(name: "HorizontKitTests", dependencies: ["HorizontKit"])
    ]
)
