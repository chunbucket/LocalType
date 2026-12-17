// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "LocalType", platforms: [.macOS(.v26)],
  dependencies: [
    .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.7")
  ],
  targets: [.target(name: "GlassBridge"), .executableTarget(name: "LocalType", dependencies: ["FluidAudio", "GlassBridge"])],
  swiftLanguageModes: [.v5])
