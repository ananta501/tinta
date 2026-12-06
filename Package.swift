// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Tinta",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "Tinta", targets: ["Tinta"])
    ],
    targets: [
        .executableTarget(
            name: "Tinta",
            path: "Sources/Tinta"
        )
    ]
)
