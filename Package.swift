// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Explorer",
    defaultLocalization: "en",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "Explorer", targets: ["Explorer"]),
        .executable(name: "DocumentOpener", targets: ["DocumentOpener"]),
        .executable(name: "meofind", targets: ["MeoFindCLI"]),
    ],
    dependencies: [
        .package(url: "https://github.com/warrenm/GLTFKit2.git", from: "0.5.14"),
    ],
    targets: [
        .target(
            name: "FileList",
            dependencies: [],
            resources: [.process("Resources")],
            swiftSettings: [
                .unsafeFlags(["-O"], .when(configuration: .release))
            ]
        ),
        .executableTarget(
            name: "Explorer",
            dependencies: [
                "FileList",
                .product(name: "GLTFKit2", package: "GLTFKit2"),
            ],
            resources: [.process("Resources")],
            swiftSettings: [
                .unsafeFlags(["-O"], .when(configuration: .release))
            ],
            linkerSettings: [
                .linkedFramework("SceneKit"),
                .linkedFramework("ModelIO"),
            ]
        ),
        .executableTarget(
            name: "DocumentOpener",
            dependencies: []
        ),
        .executableTarget(
            name: "MeoFindCLI",
            dependencies: []
        ),
        .testTarget(
            name: "FileListTests",
            dependencies: ["FileList"]),
        .testTarget(
            name: "ExplorerTests",
            dependencies: ["FileList", "Explorer"]),
        .testTarget(
            name: "ExplorerGitTests",
            dependencies: ["Explorer"])
    ]
)
