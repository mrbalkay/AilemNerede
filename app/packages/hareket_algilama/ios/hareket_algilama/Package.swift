// swift-tools-version: 5.9

import PackageDescription

let package = Package(
  name: "hareket_algilama",
  platforms: [
    .iOS("13.0")
  ],
  products: [
    .library(name: "hareket-algilama", targets: ["hareket_algilama"])
  ],
  dependencies: [
    .package(name: "FlutterFramework", path: "../FlutterFramework")
  ],
  targets: [
    .target(
      name: "hareket_algilama",
      dependencies: [
        .product(name: "FlutterFramework", package: "FlutterFramework")
      ]
    )
  ]
)
