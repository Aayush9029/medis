// swift-tools-version: 6.2
import PackageDescription


let mainActor: [SwiftSetting] = [
    .defaultIsolation(MainActor.self)
]

let package = Package(
    name: "MedisKit",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "MedisUI", targets: ["MedisUI"]),
        .library(name: "MedisFeatures", targets: ["MedisFeatures"]),
        .library(name: "RedisClient", targets: ["RedisClient"]),
        .executable(name: "medis-bench", targets: ["medis-bench"]),
    ],
    dependencies: [
        .package(url: "https://github.com/pointfreeco/swift-case-paths", from: "1.11.1"),
        .package(url: "https://github.com/pointfreeco/swift-custom-dump", from: "1.7.3"),
        .package(url: "https://github.com/pointfreeco/swift-debug-snapshots", from: "0.5.4"),
        .package(url: "https://github.com/pointfreeco/swift-dependencies", from: "1.17.2"),
        .package(url: "https://github.com/pointfreeco/swift-identified-collections", from: "1.1.1"),
        .package(url: "https://github.com/pointfreeco/swift-navigation", from: "2.11.2"),
        .package(url: "https://github.com/pointfreeco/swift-sharing", from: "2.10.1"),
        .package(url: "https://github.com/pointfreeco/swift-tagged", from: "0.10.0"),
        .package(url: "https://github.com/pointfreeco/xctest-dynamic-overlay", from: "1.13.1"),
    ],
    targets: [
        .target(name: "RESP"),
        .target(name: "RedisClient", dependencies: ["RESP"]),
        .target(name: "Keyspace", dependencies: ["RESP", "RedisClient"]),
        .target(name: "ValueFormats"),
        .target(
            name: "MedisModels",
            dependencies: [
                "RedisClient",
                "ValueFormats",
                .product(name: "CasePaths", package: "swift-case-paths"),
                .product(name: "Dependencies", package: "swift-dependencies"),
                .product(name: "DependenciesMacros", package: "swift-dependencies"),
                .product(name: "IdentifiedCollections", package: "swift-identified-collections"),
                .product(name: "IssueReporting", package: "xctest-dynamic-overlay"),
                .product(name: "Sharing", package: "swift-sharing"),
                .product(name: "Tagged", package: "swift-tagged"),
            ]
        ),
        .target(
            name: "MedisFeatures",
            dependencies: [
                "Keyspace",
                "MedisModels",
                .product(name: "DebugSnapshots", package: "swift-debug-snapshots"),
                .product(name: "SwiftNavigation", package: "swift-navigation"),
            ],
            swiftSettings: mainActor
        ),
        .target(
            name: "MedisUI",
            dependencies: [
                "MedisFeatures",
                .product(name: "SwiftUINavigation", package: "swift-navigation"),
            ],
            swiftSettings: mainActor
        ),
        .executableTarget(name: "medis-bench", dependencies: ["Keyspace", "RedisClient", "ValueFormats"]),
        .testTarget(name: "EngineTests", dependencies: ["Keyspace", "ValueFormats"]),
        .testTarget(
            name: "FeatureTests",
            dependencies: [
                "MedisFeatures",
                .product(name: "CustomDump", package: "swift-custom-dump"),
                .product(name: "DependenciesTestSupport", package: "swift-dependencies"),
            ],
            swiftSettings: mainActor
        ),
    ]
)
