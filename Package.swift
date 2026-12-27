// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "pocketcad",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        // Not "PocketCAD": Xcode then mixes it up with the app, and the UI tests sometimes do not start.
        .library(name: "PocketCADLibrary", targets: ["PocketCADCore", "PocketCADKernel", "Feedback"]),
        .library(name: "PocketCADConformance", targets: ["PocketCADConformance"]),
        .executable(name: "pocketcad", targets: ["pocketcad"]),
    ],
    targets: [
        // Manifold v4.0.0, unmodified. Only PocketCADKernel may import it.
        .target(
            name: "CManifold",
            path: "ThirdParty/manifold",
            exclude: ["LICENSE", "AUTHORS"],
            sources: ["src", "bindings/c"],
            publicHeadersPath: "bindings/c/include",
            cxxSettings: [
                .headerSearchPath("include"),
                .headerSearchPath("bindings/c"),
                .define("MANIFOLD_PAR", to: "-1"),
                // Manifold's own build does this too: fused multiply-add changes its results on ARM.
                .unsafeFlags(["-ffp-contract=off"]),
            ]
        ),
        .target(name: "PocketCADCore"),
        .target(name: "PocketCADKernel", dependencies: ["PocketCADCore", "CManifold"]),
        .target(name: "PocketCADConformance", dependencies: ["PocketCADCore"]),
        .executableTarget(
            name: "pocketcad",
            dependencies: ["PocketCADCore", "PocketCADKernel", "PocketCADConformance"]
        ),
        .testTarget(
            name: "PocketCADTests",
            dependencies: ["PocketCADCore", "PocketCADKernel", "PocketCADConformance", "Feedback"]
        ),
        // The feedback form without its screens. Knows nothing about CAD, so that other apps can copy it.
        .target(name: "Feedback"),
        .testTarget(name: "FeedbackTests", dependencies: ["Feedback"]),
    ],
    swiftLanguageModes: [.v6],
    cxxLanguageStandard: .cxx17
)
