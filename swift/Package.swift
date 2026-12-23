// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "SmartWatts",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "TuyaKit", targets: ["TuyaKit"]),
        .executable(name: "swctl", targets: ["SmartWattsCLI"]),
        .executable(name: "SmartWatts", targets: ["SmartWatts"]),
    ],
    targets: [
        .target(name: "TuyaKit"),
        .executableTarget(name: "SmartWattsCLI", dependencies: ["TuyaKit"]),
        .executableTarget(name: "SmartWatts", dependencies: ["TuyaKit"]),
        .testTarget(name: "TuyaKitTests", dependencies: ["TuyaKit"]),
    ]
)
