// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Bottery",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "Quota"),
        .executableTarget(name: "Bottery", dependencies: ["Quota"]),
        .testTarget(name: "BotteryTests", dependencies: ["Bottery", "Quota"]),
        .testTarget(name: "QuotaTests", dependencies: ["Quota"])
    ]
)
