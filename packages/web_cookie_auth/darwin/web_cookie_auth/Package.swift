// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "web_cookie_auth",
    platforms: [
        .iOS(.v15),
        .macOS(.v12)
    ],
    products: [
        .library(name: "web-cookie-auth", targets: ["web_cookie_auth"])
    ],
    dependencies: [],
    targets: [
        .target(
            name: "web_cookie_auth",
            dependencies: []
        )
    ]
)
