// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TickerBar",
    platforms: [.macOS("26.0")],
    targets: [
        .target(name: "QuoteCore"),
        .target(name: "QuoteData", dependencies: ["QuoteCore"]),
        .target(name: "QuoteUI", dependencies: ["QuoteCore", "QuoteData"]),
        .executableTarget(name: "TickerBar", dependencies: ["QuoteUI"]),
        // 开发用：把界面渲染成图片、用真实接口跑一遍，不打进 .app
        .executableTarget(name: "DevTool", dependencies: ["QuoteCore", "QuoteData", "QuoteUI"]),
        .testTarget(name: "QuoteCoreTests", dependencies: ["QuoteCore"]),
        .testTarget(name: "QuoteDataTests", dependencies: ["QuoteData"]),
    ]
)
