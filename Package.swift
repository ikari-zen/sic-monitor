// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "SiCMonitor",
    platforms: [.macOS(.v27)],
    products: [
        .library(name: "SiCCore", targets: ["SiCCore"]),
        .executable(name: "sic", targets: ["sic"]),
    ],
    targets: [
        .target(
            name: "SiCCore",
            linkerSettings: [
                // 非公開 API。公開ヘッダはなく、SDK の usr/lib/libIOReport.tbd にリンクして @_silgen_name で宣言する。
                .linkedLibrary("IOReport"),
                .linkedFramework("IOKit"),
            ]
        ),
        .executableTarget(name: "sic", dependencies: ["SiCCore"]),
        // GUI アプリ（SiC Monitor.app の中身）。scripts/bundle.sh が .app に組み立てる。
        .executableTarget(name: "SiCApp", dependencies: ["SiCCore"]),
        .testTarget(name: "SiCCoreTests", dependencies: ["SiCCore"]),
        .testTarget(name: "SiCAppTests", dependencies: ["SiCApp"]),
    ],
    swiftLanguageModes: [.v6]
)
