// swift-tools-version: 6.4

import PackageDescription

let package = Package(
  name: "BenchNitroUI",
  platforms: [.macOS(.v14)],
  dependencies: [
    .package(path: "../.nitro/macos/NitroUIApp"),
  ],
  targets: [
    .executableTarget(
      name: "BenchNitroUI",
      dependencies: [
        .product(name: "NitroUIApp", package: "NitroUIApp"),
      ],
      swiftSettings: [
        .interoperabilityMode(.Cxx),
      ]
    ),
  ],
  cxxLanguageStandard: .cxx20
)
