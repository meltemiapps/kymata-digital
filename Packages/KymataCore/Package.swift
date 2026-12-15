// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KymataCore",
    platforms: [.iOS("26.0"), .macOS("26.0")],
    products: [.library(name: "KymataCore", targets: ["KymataCore"])],
    targets: [
        // Codec2 1.2.0 (LGPL-2.1), unmodified upstream C sources. Its own warnings are silenced.
        .target(name: "CCodec2", exclude: ["COPYING.LGPL-2.1"],
                cSettings: [.headerSearchPath("."), .unsafeFlags(["-w"])]),
        .target(name: "KymataCore", dependencies: ["CCodec2"]),
        .testTarget(name: "KymataCoreTests", dependencies: ["KymataCore"]),
    ],
    swiftLanguageModes: [.v6]
)
