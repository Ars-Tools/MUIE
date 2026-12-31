// swift-tools-version: 6.4
import PackageDescription

let sharedSwiftSettings: [SwiftSetting] = [
    .enableUpcomingFeature("ApproachableConcurrency"),
]

let package = Package(
    name: "MUIE",
    platforms: [
        .macOS(.v27),
        .macCatalyst(.v27),
        .iOS(.v27),
    ],
    products: [
        .library(name: "MUIE.Style", targets: ["Style"]),
        .library(name: "MUIE.Controls", targets: ["Controls"]),
        .library(name: "MUIE.Panels", targets: ["Panels"]),
        .library(name: "MUIE.Visualizers", targets: ["Visualizers"]),
    ],
    dependencies: [
        .package(url: "https://github.com/ars-tools/muce", branch: "release"),
        .package(url: "https://github.com/ars-tools/muse", branch: "experimental"),
        .package(url: "https://github.com/ars-tools/muge.git", branch: "experimental"),
        .package(url: "https://github.com/ars-tools/mute.git", branch: "experimental"),
    ],
    targets: [
        .target(
            name: "Style",
            path: .some("Style/Sources"),
            swiftSettings: sharedSwiftSettings
        ),
        .target(
            name: "Controls",
            dependencies: ["Style"],
            path: .some("Controls/Sources"),
            swiftSettings: sharedSwiftSettings
        ),
        .target(
            name: "Panels",
            dependencies: [
                "Style",
                "Controls",
                .product(name: "MUTE.WSP", package: "mute"),
            ],
            path: .some("Panels/Sources"),
            swiftSettings: sharedSwiftSettings
        ),
        .target(
            name: "Visualizers",
            dependencies: [
                "Style",
                .product(name: "MUCE.Auxiliary", package: "muce"),
                .product(name: "MUSE.Essentials", package: "muse"),
                .product(name: "MUGE.Viewport", package: "muge"),
            ],
            path: .some("Visualizers/Sources"),
            cSettings: [
                .define("ACCELERATE_NEW_LAPACK"),
            ],
            swiftSettings: sharedSwiftSettings,
            linkerSettings: [
                .linkedFramework("Accelerate"),
                .linkedFramework("Metal"),
                .linkedFramework("QuartzCore"),
            ]
        ),
        .testTarget(
            name: "ControlTests",
            dependencies: ["Style", "Controls"],
            path: .some("Controls/Tests"),
            swiftSettings: sharedSwiftSettings
        ),
        .testTarget(
            name: "PanelTests",
            dependencies: [
                "Style",
                "Controls",
                "Panels",
                .product(name: "MUTE.WSP", package: "mute"),
            ],
            path: .some("Panels/Tests"),
            swiftSettings: sharedSwiftSettings
        ),
        .testTarget(
            name: "VisualizerTests",
            dependencies: ["Style", "Visualizers"],
            path: .some("Visualizers/Tests"),
            cSettings: [
                .define("ACCELERATE_NEW_LAPACK"),
            ],
            swiftSettings: sharedSwiftSettings
        ),
    ]
)
