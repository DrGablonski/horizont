// swift-tools-version: 6.0
// SwiftPM-Beschreibung der iPhone-App für xtool (https://xtool.sh): baut die
// App ohne Xcode, z. B. unter Linux in der CI (.github/workflows/apple-e2e.yml).
// Das eigentliche Projekt bleibt project.yml (XcodeGen) – dieses Manifest
// ergänzt es nur und wird von xcodebuild nicht gelesen.
//
// Unterschiede zum Xcode-Build: ohne Widget-Extension (die Quellen liegen in
// ../widgets und werden von hier aus nicht gebaut) und ohne Asset-Katalog
// (actool gibt es unter Linux nicht); das App-Icon setzt xtool.yml.
import PackageDescription

let package = Package(
    name: "HorizontiPhone",
    platforms: [
        .iOS(.v17)
    ],
    products: [
        // xtool erwartet genau ein Library-Produkt: die App.
        .library(name: "HorizontiPhone", targets: ["HorizontiPhone"])
    ],
    dependencies: [
        .package(path: "../Packages/HorizontKit")
    ],
    targets: [
        .target(
            name: "HorizontiPhone",
            dependencies: [
                .product(name: "HorizontKit", package: "HorizontKit"),
                .product(name: "HorizontUI", package: "HorizontKit")
            ],
            path: "Sources"
        )
    ],
    // Wie SWIFT_VERSION 5.9 in project.yml.
    swiftLanguageModes: [.v5]
)
