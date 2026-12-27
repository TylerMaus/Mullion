// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Mullion",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Mullion", targets: ["Mullion"]),
        .executable(name: "MullionInstaller", targets: ["MullionInstaller"])
    ],
    targets: [
        .executableTarget(name: "Mullion"),
        .executableTarget(name: "MullionInstaller"),
        .testTarget(name: "MullionInstallerTests", dependencies: ["MullionInstaller"]),
        .testTarget(name: "MullionTests", dependencies: ["Mullion"])
    ]
)
