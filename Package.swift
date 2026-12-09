// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "omux",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .executable(name: "omux", targets: ["Omux"]),
        .executable(name: "omux-pty", targets: ["OmuxPTY"]),
        .executable(name: "omuxctl", targets: ["OmuxControl"]),
        .library(name: "OmuxSessions", targets: ["OmuxSessions"]),
    ],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", exact: "1.21.0"),
        .package(url: "https://github.com/sparkle-project/Sparkle.git", exact: "2.11.0-beta.2")
    ],
    targets: [
        .target(name: "OmuxSessions", resources: [.process("Resources")]),
        .executableTarget(name: "OmuxPTY"),
        .executableTarget(name: "OmuxControl", dependencies: ["OmuxSessions"]),
        .executableTarget(
            name: "Omux",
            dependencies: ["OmuxSessions", .product(name: "SwiftTerm", package: "SwiftTerm"),
                           .product(name: "Sparkle", package: "Sparkle", condition: .when(platforms: [.macOS]))],
            swiftSettings: [.defaultIsolation(MainActor.self)],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "OmuxTests", dependencies: ["OmuxSessions", "Omux"])
    ]
)
