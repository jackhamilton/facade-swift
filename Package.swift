// swift-tools-version: 6.3
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription
import CompilerPluginSupport

let package = Package(
    name: "facade-swift",
    platforms: [
        .macOS(.v15),
        .iOS("18.0")
    ],
    products: [
        // Products define the executables and libraries a package produces, making them visible to other packages.
        .library(
            name: "facade-swift",
            targets: ["facade-swift"]
        ),
    ],
    dependencies: [
        .package(path: "Macros")
    ],
    targets: [
        // Targets are the basic building blocks of a package, defining a module or a test suite.
        // Targets can depend on other targets in this package and products from dependencies.
        .target(
            name: "facade-swift",
            dependencies: [
                .product(name: "FacadeMacros", package: "Macros")
            ],
            plugins: [
                .plugin(name: "FacadeProviderPlugin", package: "Macros")
            ]
        ),
        .testTarget(
            name: "facade-swiftTests",
            dependencies: ["facade-swift"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
