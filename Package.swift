// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "DeskLeaf",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "DeskLeaf", targets: ["DeskLeaf"]),
        .executable(name: "deskleafctl", targets: ["LeafControl"]),
    ],
    targets: [
        .target(name: "LeafCore"),
        .target(name: "LeafMac", dependencies: ["LeafCore"]),
        .executableTarget(name: "DeskLeaf", dependencies: ["LeafCore", "LeafMac"]),
        .executableTarget(name: "LeafControl", dependencies: ["LeafCore"]),
        .testTarget(name: "LeafCoreTests", dependencies: ["LeafCore", "LeafMac"], path: "tests/LeafCoreTests"),
    ]
)
