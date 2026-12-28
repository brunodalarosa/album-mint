// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AlbumMint",
    defaultLocalization: "en",
    platforms: [
        .macOS("26.0")
    ],
    products: [
        .executable(
            name: "AlbumMint",
            targets: ["AlbumMintApp"]
        )
    ],
    targets: [
        .target(
            name: "AlbumMintCore",
            resources: [.process("Resources")]
        ),
        .target(
            name: "AlbumMintPhotoKit",
            dependencies: ["AlbumMintCore"]
        ),
        .executableTarget(
            name: "AlbumMintApp",
            dependencies: [
                "AlbumMintCore",
                "AlbumMintPhotoKit"
            ],
            linkerSettings: [
                .linkedFramework("AVKit")
            ]
        ),
        .testTarget(
            name: "AlbumMintCoreTests",
            dependencies: [
                "AlbumMintCore",
                "AlbumMintPhotoKit",
                "AlbumMintApp"
            ]
        )
    ]
)
