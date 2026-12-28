// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NiscalaSCP",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "MacSCPCore", targets: ["MacSCPCore"]),
        .executable(name: "NiscalaSCP", targets: ["NiscalaSCP"])
    ],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", "1.6.0"..<"1.99.0")
    ],
    targets: [
        .target(
            name: "CLibSSH2Bridge",
            path: "Sources/CLibSSH2Bridge",
            publicHeadersPath: "include",
            cSettings: [
                .unsafeFlags(["-I/opt/homebrew/opt/libssh2/include"])
            ],
            linkerSettings: [
                .unsafeFlags(["-L/opt/homebrew/opt/libssh2/lib", "-lssh2"])
            ]
        ),
        .target(
            name: "CLibCurlBridge",
            path: "Sources/CLibCurlBridge",
            publicHeadersPath: "include",
            cSettings: [
                .unsafeFlags(["-I/opt/homebrew/opt/curl/include"])
            ],
            linkerSettings: [
                .unsafeFlags(["-L/opt/homebrew/opt/curl/lib", "-lcurl"])
            ]
        ),
        .target(
            name: "MacSCPCore",
            dependencies: [
                "CLibSSH2Bridge",
                "CLibCurlBridge"
            ],
            path: "Sources/MacSCPCore",
            swiftSettings: [
                .unsafeFlags([
                    "-Xcc", "-I/opt/homebrew/opt/libssh2/include",
                    "-Xcc", "-I/opt/homebrew/opt/curl/include"
                ])
            ],
            linkerSettings: [
                .linkedFramework("Security"),
                .unsafeFlags([
                    "-L/opt/homebrew/opt/libssh2/lib", "-lssh2",
                    "-L/opt/homebrew/opt/curl/lib", "-lcurl"
                ])
            ]
        ),
        .target(
            name: "CPTYBridge",
            path: "Sources/CPTYBridge",
            publicHeadersPath: "include"
        ),
        .executableTarget(
            name: "NiscalaSCP",
            dependencies: [
                "MacSCPCore",
                "CPTYBridge",
                .product(name: "SwiftTerm", package: "SwiftTerm")
            ],
            path: "Sources/MacSCPApp",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI")
            ]
        ),
        .executableTarget(
            name: "NiscalaSCPTestRunner",
            dependencies: ["MacSCPCore"],
            path: "Sources/MacSCPTestRunner"
        ),
        .testTarget(
            name: "MacSCPCoreTests",
            dependencies: ["MacSCPCore"],
            path: "Tests/MacSCPCoreTests"
        )
    ]
)
