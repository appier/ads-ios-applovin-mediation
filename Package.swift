// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AppierAdsApplovinMediation",
    platforms: [.iOS(.v13)],
    products: [
        .library(name: "AppierAdsApplovinMediation", targets: ["AppierAdsApplovinMediation"])
    ],
    dependencies: [
        .package(url: "https://github.com/appier/ads-ios-sdk", "2.3.0"..<"3.0.0"),
        .package(url: "https://github.com/AppLovin/AppLovin-MAX-Swift-Package.git", "13.7.1"..<"14.0.0")
    ],
    targets: [
        .target(
            name: "AppierAdsApplovinMediation",
            dependencies: [
                .product(name: "AppierAds", package: "ads-ios-sdk"),
                .product(name: "AppLovinSDK", package: "AppLovin-MAX-Swift-Package")
            ],
            path: "AppierAdsApplovinMediation/Classes",
            publicHeadersPath: "."
        )
    ]
)
