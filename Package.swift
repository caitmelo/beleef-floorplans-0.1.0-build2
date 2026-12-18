// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "BeleefCore",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [.library(name: "BeleefCore", targets: ["BeleefCore"])],
    targets: [
        .target(name: "FieldRules", path: "Beleef/Rules", publicHeadersPath: "include",
                linkerSettings: [.linkedLibrary("m")]),
        .target(name: "BeleefCore", dependencies: ["FieldRules"], path: "Beleef/Core"),
        .testTarget(name: "BeleefCoreTests", dependencies: ["BeleefCore"], path: "Tests")
    ]
)
