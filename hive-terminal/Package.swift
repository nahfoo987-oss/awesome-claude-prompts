// swift-tools-version:6.2
import PackageDescription

// HiveCore is platform-neutral so its tests also run on Linux. The app needs macOS.
var products: [Product] = [.library(name: "HiveCore", targets: ["HiveCore"]), .executable(name: "hive", targets: ["HiveCommand"])]
var dependencies: [Package.Dependency] = []
var targets: [Target] = [
    .target(name: "HiveCore"),
    .executableTarget(name: "HiveCommand", dependencies: ["HiveCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
    .testTarget(name: "HiveCoreTests", dependencies: ["HiveCore"]),
]

#if os(macOS)
products.append(.executable(name: "HiveTerminal", targets: ["HiveTerminal"]))
dependencies.append(.package(url: "https://github.com/migueldeicaza/SwiftTerm", exact: "1.99.6"))
targets.append(
    .executableTarget(
        name: "HiveTerminal",
        dependencies: ["HiveCore", .product(name: "SwiftTerm", package: "SwiftTerm")],
        resources: [.copy("Resources/Fonts")],
        swiftSettings: [
            .swiftLanguageMode(.v5),
            // The self-driving verification scenario is compiled into debug builds only.
            .define("HIVE_VERIFY", .when(configuration: .debug)),
        ]
    )
)
#endif

let package = Package(
    name: "HiveTerminal",
    platforms: [.macOS(.v15)],
    products: products,
    dependencies: dependencies,
    targets: targets
)
