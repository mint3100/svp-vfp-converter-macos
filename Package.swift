// swift-tools-version:5.9
// SynthV (.svp) <-> VOX Factory (.vfp) converter: a SwiftUI app and a command-line tool on one shared core.
import PackageDescription

let package = Package(
    name: "SVPVFPConverter",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "SVPVFPConverter", targets: ["SVPVFPConverter"]),
        .executable(name: "svpvfp", targets: ["svpvfp"]),
        .library(name: "ConverterCore", targets: ["ConverterCore"]),
    ],
    targets: [
        // the conversion rules, ported from svp2vfp.py / vfp2svp.py / vf_syllable.js
        .target(name: "ConverterCore"),
        // the GUI app
        .executableTarget(name: "SVPVFPConverter", dependencies: ["ConverterCore"]),
        // the same conversions from the command line (same options and output as the Python scripts)
        .executableTarget(name: "svpvfp", dependencies: ["ConverterCore"]),
    ]
)
