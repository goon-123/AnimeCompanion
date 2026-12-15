// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AnimeCore",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [.library(name: "AnimeCore", targets: ["AnimeCore"])],
    dependencies: [.package(url: "https://github.com/scinfu/SwiftSoup.git", exact: "2.14.3")],
    targets: [
        .systemLibrary(name: "CZlib", pkgConfig: "zlib", providers: [.apt(["zlib1g-dev"])]),
        .systemLibrary(name: "CSQLite", pkgConfig: "sqlite3", providers: [.apt(["libsqlite3-dev"])]),
        .target(name: "AnimeCore", dependencies: ["CZlib", .target(name: "CSQLite", condition: .when(platforms: [.linux])), "SwiftSoup"]),
        .testTarget(name: "AnimeCoreTests", dependencies: ["AnimeCore"], resources: [.process("Fixtures")])
    ]
)
