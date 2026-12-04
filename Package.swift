// swift-tools-version: 6.1

import PackageDescription

let package = Package(
  name: "McEfeeKit",
  platforms: [
    .macOS(.v14), .iOS(.v17),
  ],
  products: [
    .library(
      name: "McEfeeKit",
      targets: ["McEfeeKit"]
    ),
    .library(
      name: "McEfeeKitPersistence",
      targets: ["McEfeeKitPersistence"]
    ),
    .library(
      name: "McEfeeKitPersistenceTesting",
      targets: ["McEfeeKitPersistenceTesting"]
    ),
  ],
  targets: [
    .target(
      name: "McEfeeKit"),
    .testTarget(
      name: "McEfeeKitTests",
      dependencies: ["McEfeeKit"]
    ),
    .target(
      name: "McEfeeKitPersistence"),
    .target(
      name: "McEfeeKitPersistenceTesting",
      dependencies: ["McEfeeKitPersistence"]
    ),
    .testTarget(
      name: "McEfeeKitPersistenceTests",
      dependencies: ["McEfeeKitPersistence", "McEfeeKitPersistenceTesting"],
      resources: [.copy("Fixtures"), .copy("Conformance")]
    ),
  ]
)
