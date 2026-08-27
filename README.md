# facade-swift

## Setup

Add `facade-swift` as an ordinary Swift package dependency:

```swift
dependencies: [
    .package(url: "https://github.com/jackhamilton/facade-swift", from: "0.1.0")
]
```

Then depend on the library product:

```swift
.target(
    name: "App",
    dependencies: [
        .product(name: "facade-swift", package: "facade-swift")
    ]
)
```

The provider build plugin is attached to the library target and runs automatically when that target is built. It generates the provider registry and reports missing providers at compile time.

If your own target declares `@Facade` or `@Provider` types, attach the plugin to that target as well:

```swift
.target(
    name: "App",
    dependencies: [
        .product(name: "facade-swift", package: "facade-swift"),
        .product(name: "FacadeMacros", package: "Macros")
    ],
    plugins: [
        .plugin(name: "FacadeProviderPlugin", package: "Macros")
    ]
)
```

For a local checkout, reference the nested package with:

```swift
.package(path: "../facade-swift/Macros")
```
