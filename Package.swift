// swift-tools-version: 6.0

import Foundation
import PackageDescription

let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let vendorLlamaRoot = packageRoot.appendingPathComponent(".vendor/llama.cpp")
let vendorLlamaBuild = vendorLlamaRoot.appendingPathComponent("build/bin")
let usesVendoredLlama = FileManager.default.fileExists(
    atPath: vendorLlamaBuild.appendingPathComponent("libllama.dylib").path
) || FileManager.default.fileExists(
    atPath: vendorLlamaBuild.appendingPathComponent("libllama.0.dylib").path
)

let llamaCFlags = usesVendoredLlama
    ? [
        "-I\(vendorLlamaRoot.appendingPathComponent("include").path)",
        "-I\(vendorLlamaRoot.appendingPathComponent("ggml/include").path)"
    ]
    : ["-I/opt/homebrew/include"]

let llamaLinkFlags = usesVendoredLlama
    ? [
        "-L\(vendorLlamaBuild.path)",
        "-Xlinker", "-rpath",
        "-Xlinker", vendorLlamaBuild.path
    ]
    : ["-L/opt/homebrew/lib"]

let package = Package(
    name: "LocalTypist",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "LocalTypistCore", targets: ["LocalTypistCore"]),
        .executable(name: "LocalTypist", targets: ["LocalTypistApp"])
    ],
    targets: [
        .target(
            name: "LocalTypistCore",
            path: "Sources/LocalTypistCore"
        ),
        .target(
            name: "CLlamaBridge",
            path: "Sources/CLlamaBridge",
            publicHeadersPath: "include",
            cSettings: [
                .unsafeFlags(llamaCFlags)
            ],
            linkerSettings: [
                .unsafeFlags(llamaLinkFlags),
                .linkedLibrary("ggml"),
                .linkedLibrary("llama")
            ]
        ),
        .executableTarget(
            name: "LocalTypistApp",
            dependencies: ["LocalTypistCore", "CLlamaBridge"],
            path: "Sources/LocalTypistApp"
        ),
        .testTarget(
            name: "LocalTypistCoreTests",
            dependencies: ["LocalTypistCore"],
            path: "Tests/LocalTypistCoreTests"
        ),
        .testTarget(
            name: "LocalTypistAppTests",
            dependencies: ["LocalTypistApp"],
            path: "Tests/LocalTypistAppTests"
        )
    ]
)
