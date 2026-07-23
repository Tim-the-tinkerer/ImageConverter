// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ImageConverter",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "ImageConverter", targets: ["ImageConverter"]),
    ],
    dependencies: [
        // Google libwebp (encode/decode) — macOS ImageIO cannot encode WebP.
        .package(url: "https://github.com/SDWebImage/libwebp-Xcode.git", from: "1.5.0"),
    ],
    targets: [
        .executableTarget(
            name: "ImageConverter",
            dependencies: [
                .product(name: "libwebp", package: "libwebp-Xcode"),
            ],
            path: "Sources/ImageConverter",
            resources: [.process("Resources")]
        ),
    ]
)
