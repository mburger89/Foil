// swift-tools-version: 6.1
import PackageDescription

// MetalUI's SDL backend (`MetalUISDL`) is compiled only when its `SDL` trait is on: on Linux
// and Windows. `AccessKit` is its screen-reader bridge. macOS uses AppKit and needs neither.
#if os(Linux) || os(Windows)
let metalUITraits: Set<Package.Dependency.Trait> = ["SDL", "AccessKit"]
#else
let metalUITraits: Set<Package.Dependency.Trait> = [.defaults]
#endif

let package = Package(
    name: "Foil",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Foil", targets: ["Foil"]),
        .library(name: "FoilCore", targets: ["FoilCore"]),
        .library(name: "FoilVault", targets: ["FoilVault"])
    ],
    dependencies: [
        .package(name: "MetalUI", path: "../MetalUI", traits: metalUITraits)
    ],
    targets: [
        .target(
            name: "FoilCore",
            dependencies: [.product(name: "MetalUIMarkdown", package: "MetalUI")]
        ),
        .target(name: "FoilVault", dependencies: ["FoilCore"]),
        .executableTarget(
            name: "Foil",
            dependencies: [
                "FoilCore",
                .product(name: "MetalUI", package: "MetalUI"),
                .product(name: "MetalUISDL", package: "MetalUI", condition: .when(platforms: [.linux, .windows])),
                // On every platform: with a platform condition SwiftPM drops their C modules on macOS.
                .product(name: "MetalUIPortableText", package: "MetalUI"),
                .product(name: "MetalUISystemFonts", package: "MetalUI")
            ]
        ),
        .testTarget(name: "FoilCoreTests", dependencies: ["FoilCore"], resources: [.copy("Fixtures")]),
        .testTarget(name: "FoilVaultTests", dependencies: ["FoilVault"])
    ],
    swiftLanguageModes: [.v6]
)
