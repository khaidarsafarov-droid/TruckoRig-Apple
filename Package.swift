// swift-tools-version: 5.9
import PackageDescription

// The iOS app is built from TruckoRig.xcodeproj. This package exists so the pure-Foundation
// domain layer (parsers, week math, goal calculators) can be built and tested with `swift test`
// on any machine or CI runner, including Linux, without Xcode.
let package = Package(
    name: "TruckoRigDomain",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [
        .library(name: "TruckoRigDomain", targets: ["TruckoRigDomain"]),
    ],
    targets: [
        .target(
            name: "TruckoRigDomain",
            path: "TruckoRig/Domain"
        ),
        .testTarget(
            name: "TruckoRigDomainTests",
            dependencies: ["TruckoRigDomain"],
            path: "Tests/TruckoRigDomainTests",
            resources: [
                .copy("Resources/ratecon-corpus"),
                .copy("Resources/parser-corpus"),
                .copy("Resources/finance_test_vectors.json"),
                .copy("Resources/backup_cross_platform_v1.json"),
                .copy("Resources/receipt_vectors.json"),
                .copy("Resources/service_vectors.json"),
                .copy("Resources/tax_engine_vectors_v1.json"),
                .copy("Resources/rate_map_vectors_v1.json"),
            ]
        ),
    ]
)
