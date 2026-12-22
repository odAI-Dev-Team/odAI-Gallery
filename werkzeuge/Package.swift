// swift-tools-version: 6.0
import PackageDescription

// Prüfprogramm und Galerie-Werkzeug, dieselben Dateien wie in odAI (scripts/gallery-sync.sh dort). MIT.
let package = Package(
    name: "odai-gallery-tools",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "odai-module-check", targets: ["odai-module-check"]),
        .executable(name: "odai-gallery", targets: ["odai-gallery"]),
    ],
    targets: [
        .target(name: "ModuleFormat"),
        .executableTarget(name: "odai-module-check", dependencies: ["ModuleFormat"]),
        .executableTarget(name: "odai-gallery", dependencies: ["ModuleFormat"]),
    ]
)
