// swift-tools-version: 5.9
import PackageDescription

// Test the screenshot lifecycle and anti-doomscroll logic independently of
// the app's window management and Xcode dependencies.
let package = Package(
    name: "ScreenshotDragLifecycle",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ScreenshotDragLifecycle", targets: ["ScreenshotDragLifecycle"])
    ],
    targets: [
        .target(
            name: "AntiDoomscrollLogic",
            path: "boringNotch/components/AntiDoomscroll/Logic"
        ),
        .testTarget(
            name: "AntiDoomscrollTests",
            dependencies: ["AntiDoomscrollLogic"],
            path: "Tests/AntiDoomscrollTests"
        ),
        .target(
            name: "ScreenshotDragLifecycle",
            path: "boringNotch/components/Screenshots/Services",
            sources: ["ScreenshotDragBatch.swift"]
        ),
        .testTarget(
            name: "ScreenshotDragLifecycleTests",
            dependencies: ["ScreenshotDragLifecycle"],
            path: "Tests/ScreenshotDragLifecycleTests"
        )
    ]
)
