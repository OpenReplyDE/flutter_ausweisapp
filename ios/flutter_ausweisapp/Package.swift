// swift-tools-version: 5.9
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "flutter_ausweisapp",
    // The SDK itself needs iOS 17. On iOS 16, apps start and the plugin
    // reports the SDK as unavailable (see SdkLibrary.swift).
    platforms: [.iOS("16.0")],
    products: [
        .library(name: "flutter-ausweisapp", targets: ["flutter_ausweisapp"])
    ],
    dependencies: [
        .package(url: "https://github.com/Governikus/AusweisApp2-SDK-iOS", exact: "2.6.3"),
    ],
    targets: [
        .target(
            name: "flutter_ausweisapp",
            dependencies: [.product(name: "AusweisApp2", package: "AusweisApp2-SDK-iOS")],
            resources: [
                // If your plugin requires a privacy manifest, for example if it uses any required
                // reason APIs, update the PrivacyInfo.xcprivacy file to describe your plugin's
                // privacy impact, and then uncomment these lines. For more information, see
                // https://developer.apple.com/documentation/bundleresources/privacy_manifest_files
                // .process("PrivacyInfo.xcprivacy"),

                // If you have other resources that need to be bundled with your plugin, refer to
                // the following instructions to add them:
                // https://developer.apple.com/documentation/xcode/bundling-resources-with-a-swift-package
            ],
            linkerSettings: [
                // The framework is embedded in the app, but the plugin opens it
                // only at runtime and uses none of its symbols. This flag drops
                // it from the libraries the app loads at launch; on iOS 16 that
                // load would end the launch.
                .unsafeFlags(["-Xlinker", "-dead_strip_dylibs"])
            ]
        )
    ]
)
