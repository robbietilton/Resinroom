// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Resinroom",
    platforms: [.macOS(.v14)],
    products: [.library(name: "ResinroomCore", targets: ["ResinroomCore"])],
    targets: [
        .target(name: "ResinroomCore", path: "Sources/ResinroomCore"),
        .testTarget(name: "ResinroomCoreTests", dependencies: ["ResinroomCore"], path: "Tests/ResinroomCoreTests")
    ]
)
