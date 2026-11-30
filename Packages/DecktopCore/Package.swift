// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DecktopCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "DecktopCore", targets: ["DecktopCore"])
    ],
    targets: [
        .target(name: "DecktopCore"),
        .testTarget(name: "DecktopCoreTests", dependencies: ["DecktopCore"])
    ]
)
