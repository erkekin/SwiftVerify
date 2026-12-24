// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SwiftFunctions",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "SwiftFunctionsLib", targets: ["SwiftFunctionsLib"]),
        .executable(name: "SwiftFunctionsFixture", targets: ["SwiftFunctionsFixture"]),
        .executable(name: "SwiftFunctionsBuggyFixture", targets: ["SwiftFunctionsBuggyFixture"]),
    ],
    targets: [
        .target(
            name: "SwiftFunctionsLib"
        ),
        .executableTarget(
            name: "SwiftFunctionsFixture",
            dependencies: ["SwiftFunctionsLib"]
        ),
        .executableTarget(
            name: "SwiftFunctionsBuggyFixture"
        ),
    ]
)
