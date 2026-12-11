// swift-tools-version: 6.4
import PackageDescription

let sharedSwiftSettings: [SwiftSetting] = [
    .enableUpcomingFeature("ApproachableConcurrency"),
]

let package = Package(
    name: "MUIE",
    platforms: [
        .macOS(.v14),
        .iOS(.v17),
    ],
    products: [
        .library(name: "MUIE.Style", targets: ["Style"]),
        .library(name: "MUIE.Controls", targets: ["Controls"]),
        .library(name: "MUIE.Panels", targets: ["Panels"]),
        .library(name: "MUIE.Visualizers", targets: ["Visualizers"]),
    ],
    targets: [
        .target(
            name: "Style",
            path: .some("Style/Sources"),
            swiftSettings: sharedSwiftSettings,
            linkerSettings: [
                .linkedFramework("AudioToolbox"),
            ]
        ),
        .target(
            name: "Controls",
            dependencies: ["Style"],
            path: .some("Controls/Sources"),
            swiftSettings: sharedSwiftSettings
        ),
        .target(
            name: "Panels",
            dependencies: ["Style", "Controls"],
            path: .some("Panels/Sources"),
            swiftSettings: sharedSwiftSettings
        ),
        .target(
            name: "Visualizers",
            dependencies: ["Style"],
            path: .some("Visualizers/Sources"),
            resources: [
                .copy("Visualizers.metal"),
            ],
            swiftSettings: sharedSwiftSettings,
            linkerSettings: [
                .linkedFramework("Accelerate"),
                .linkedFramework("Metal"),
                .linkedFramework("MetalKit"),
            ]
        ),
        .testTarget(
            name: "PanelTests",
            dependencies: ["Style", "Controls", "Panels"],
            path: .some("Panels/Tests"),
            swiftSettings: sharedSwiftSettings
        ),
        .testTarget(
            name: "VisualizerTests",
            dependencies: ["Style", "Visualizers"],
            path: .some("Visualizers/Tests"),
            swiftSettings: sharedSwiftSettings
        ),
    ]
)
