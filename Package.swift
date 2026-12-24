// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SwiftVerify",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "swift-verify", targets: ["SwiftVerify"]),
        .library(name: "MachOReader", targets: ["MachOReader"]),
        .library(name: "ARM64Extractor", targets: ["ARM64Extractor"]),
        .library(name: "LeanBridge", targets: ["LeanBridge"]),
    ],
    targets: [
        .target(
            name: "MachOReader"
        ),
        .target(
            name: "ARM64Extractor",
            dependencies: ["MachOReader"]
        ),
        .target(
            name: "LeanBridge",
            dependencies: ["MachOReader", "ARM64Extractor"]
        ),
        .executableTarget(
            name: "SwiftVerify",
            dependencies: ["MachOReader", "ARM64Extractor", "LeanBridge"]
        ),
        .testTarget(
            name: "SwiftVerifyTests",
            dependencies: ["MachOReader", "ARM64Extractor", "LeanBridge"]
        ),
    ]
)
