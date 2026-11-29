// swift-tools-version:5.10
import PackageDescription

let package = Package(
  name: "MagicBall",
  platforms: [.macOS(.v14)],
  products: [
    .executable(name: "MagicBall", targets: ["MagicBall"]),
  ],
  targets: [
    // Pure logic: models, approval policy, scheduling, parsing. No AppKit, no I/O.
    .target(name: "MagicBallCore"),
    // App shell: AppKit/SwiftUI, processes, speech, files.
    .executableTarget(name: "MagicBall", dependencies: ["MagicBallCore"]),
    .testTarget(name: "MagicBallCoreTests", dependencies: ["MagicBallCore"]),
  ]
)
