// swift-tools-version:5.9
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let name = "Communicator"

let package = Package(
    name: name,
    platforms: [.iOS("15.5"), .watchOS("8.5")],
    products: [.library(name: name, targets: [name])],
    targets: [
        .target(name: name, path: "Sources"),
        .testTarget(name: "CommunicatorTests", dependencies: [.target(name: name)], path: "Tests/CommunicatorTests"),
    ],
    swiftLanguageVersions: [.v5]
)
