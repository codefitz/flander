// swift-tools-version: 6.1

import PackageDescription

let package = Package(
    name: "Flander",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Flander", targets: ["Flander"])
    ],
    targets: [
        .executableTarget(name: "Flander", resources: [.copy("Resources/Flander.icns")])
    ]
)
