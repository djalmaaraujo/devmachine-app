// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "DevmachineApp",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "DevmachineCore", targets: ["DevmachineCore"]),
        .library(name: "HarnessUsageKit", targets: ["HarnessUsageKit"]),
        .executable(name: "DevmachineApp", targets: ["DevmachineApp"])
    ],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", revision: "9fc2d2fc627f291727e82d5449ec22df76320671"),
        .package(path: "Packages/HighlightSwift"),
        .package(url: "https://github.com/gonzalezreal/swift-markdown-ui.git", from: "2.4.0"),
        .package(url: "https://github.com/jpsim/Yams.git", from: "5.1.0"),
        .package(url: "https://github.com/HugoluizMTB/PainelKit.git", from: "0.2.0")
    ],
    targets: [
        .target(
            name: "DevmachineCore",
            dependencies: [.product(name: "Yams", package: "Yams")],
            resources: [.copy("Themes/BuiltIn")]
        ),
        .target(name: "HarnessUsageKit"),
        .executableTarget(
            name: "DevmachineApp",
            dependencies: [
                "DevmachineCore",
                "HarnessUsageKit",
                .product(name: "SwiftTerm", package: "SwiftTerm"),
                .product(name: "HighlightSwift", package: "HighlightSwift"),
                .product(name: "MarkdownUI", package: "swift-markdown-ui"),
                .product(name: "PainelKit", package: "PainelKit")
            ]
        ),
        .testTarget(
            name: "DevmachineCoreTests",
            dependencies: ["DevmachineCore"],
            exclude: ["Fixtures"]
        ),
        .testTarget(
            name: "HarnessUsageKitTests",
            dependencies: ["HarnessUsageKit"]
        ),
        .testTarget(
            name: "HighlightSwiftTests",
            dependencies: [.product(name: "HighlightSwift", package: "HighlightSwift")]
        ),
        .testTarget(
            name: "DevmachineAppTests",
            dependencies: ["DevmachineApp", .product(name: "PainelKit", package: "PainelKit")]
        )
    ]
)
