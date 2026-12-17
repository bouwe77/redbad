// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Conzo",
    platforms: [.macOS("27.0")],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm", from: "1.99.6")
    ],
    targets: [
        .executableTarget(name: "Conzo", dependencies: ["SwiftTerm"])
    ]
)
