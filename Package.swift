// swift-tools-version: 6.2
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "VideoToImage",
    platforms: [
        .macOS(.v12),
        .iOS(.v15)
    ],
    products: [
        .library(
            name: "VideoToImage",
            targets: ["VideoToImage"]
        )
    ],
    targets: [
        .target(
            name: "VideoToImage"
        )
    ]
)
