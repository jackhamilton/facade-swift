// swift-tools-version: 6.3

import PackageDescription
import CompilerPluginSupport

let package = Package(
    name: "FacadeMacros",
    platforms: [
        .macOS(.v15),
        .iOS("18.0")
    ],
    products: [
        .library(
            name: "FacadeMacros",
            targets: ["FacadeMacros"]
        ),
        .plugin(
            name: "FacadeProviderPlugin",
            targets: ["FacadeProviderPlugin"]
        )
    ],
    dependencies: [
        .package(
            url: "https://github.com/swiftlang/swift-syntax.git",
            from: "603.0.0"
        )
    ],
    targets: [
        .macro(
            name: "FacadeMacrosPlugin",
            dependencies: [
                .product(name: "SwiftCompilerPlugin", package: "swift-syntax"),
                .product(name: "SwiftDiagnostics", package: "swift-syntax"),
                .product(name: "SwiftSyntax", package: "swift-syntax"),
                .product(name: "SwiftSyntaxMacros", package: "swift-syntax")
            ]
        ),
        .target(
            name: "FacadeMacros",
            dependencies: ["FacadeMacrosPlugin"]
        ),
        .executableTarget(
            name: "FacadeProviderScanner",
            dependencies: [
                .product(name: "SwiftParser", package: "swift-syntax"),
                .product(name: "SwiftSyntax", package: "swift-syntax")
            ]
        ),
        .plugin(
            name: "FacadeProviderPlugin",
            capability: .buildTool(),
            dependencies: ["FacadeProviderScanner"]
        )
    ],
    swiftLanguageModes: [.v6]
)
