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
        .library(name: "FoilVault", targets: ["FoilVault"]),
        .library(name: "FoilApp", targets: ["FoilApp"])
    ],
    dependencies: [
        .package(name: "MetalUI", path: "../MetalUI", traits: metalUITraits)
    ],
    targets: [
        .target(
            name: "FoilCore",
            dependencies: [.product(name: "MetalUIMarkdown", package: "MetalUI")]
        ),
        // The SQLite amalgamation (public domain), vendored. Flags are `cSettings` defines: SwiftPM refuses
        // `unsafeFlags` in a dependency.
        .target(
            name: "CSQLite",
            cSettings: [
                .define("SQLITE_ENABLE_FTS5"),
                .define("SQLITE_THREADSAFE", to: "2"),
                .define("SQLITE_DQS", to: "0"),
                .define("SQLITE_DEFAULT_MEMSTATUS", to: "0"),
                .define("SQLITE_OMIT_LOAD_EXTENSION"),
                .define("SQLITE_OMIT_DEPRECATED"),
                .define("SQLITE_DEFAULT_FOREIGN_KEYS", to: "1"),
                // SQLite's own definitions, given up front: on macOS `<sys/param.h>` defines them too and clang
                // warns "ambiguous expansion of macro" at 63 uses.
                .define("MIN(A,B)", to: "((A)<(B)?(A):(B))"),
                .define("MAX(A,B)", to: "((A)>(B)?(A):(B))")
            ],
            linkerSettings: [.linkedLibrary("m", .when(platforms: [.linux]))]
        ),
        .target(name: "FoilVault", dependencies: ["FoilCore", "CSQLite"]),
        // The shell: windows, the sidebar tree and the editor pane, over MetalUI. The `Foil` executable only launches it.
        .target(
            name: "FoilApp",
            dependencies: [
                "FoilCore",
                "FoilVault",
                .product(name: "MetalUI", package: "MetalUI"),
                .product(name: "MetalUISDL", package: "MetalUI", condition: .when(platforms: [.linux, .windows])),
                // On every platform: with a platform condition SwiftPM drops their C modules on macOS.
                .product(name: "MetalUIPortableText", package: "MetalUI"),
                .product(name: "MetalUISystemFonts", package: "MetalUI")
            ]
        ),
        .executableTarget(
            name: "Foil",
            dependencies: [
                "FoilApp",
                .product(name: "MetalUI", package: "MetalUI")
            ]
        ),
        .testTarget(name: "FoilCoreTests", dependencies: ["FoilCore"], resources: [.copy("Fixtures")]),
        .testTarget(name: "FoilVaultTests", dependencies: ["FoilVault"]),
        .testTarget(
            name: "FoilAppTests",
            dependencies: [
                "FoilApp",
                "FoilVault",
                .product(name: "MetalUI", package: "MetalUI"),
                .product(name: "MetalUITesting", package: "MetalUI"),
                .product(name: "MetalUIPortableText", package: "MetalUI"),
                .product(name: "MetalUISystemFonts", package: "MetalUI")
            ]
        )
    ],
    swiftLanguageModes: [.v6]
)
