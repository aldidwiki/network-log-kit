// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "NetworkLogKit",
    platforms: [.iOS(.v15)],
    products: [
        .library(name: "NetworkLogKit", targets: ["NetworkLogKit"])
    ],
    dependencies: [
        .package(url: "https://github.com/Alamofire/Alamofire", from: "5.6.4")
    ],
    targets: [
        .target(name: "NetworkLogKit", dependencies: [
            .product(name: "Alamofire", package: "Alamofire")
        ]),
        .testTarget(name: "NetworkLogKitTests", dependencies: [
            "NetworkLogKit",
            .product(name: "Alamofire", package: "Alamofire")
        ])
    ]
)
