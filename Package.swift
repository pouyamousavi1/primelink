// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Booklet",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "primelinkctl", targets: ["primelinkctl"]),
        .executable(name: "PrimeLinkApp", targets: ["PrimeLinkApp"]),
    ],
    targets: [
        // ---- Pure, no I/O, no system frameworks ----
        .target(name: "Units"),
        .target(name: "IPPCore"),
        .target(name: "Imposition", dependencies: ["Units"]),
        .target(name: "DeviceCalibration", dependencies: ["Units", "Imposition"]),

        // ---- Parsing / building: pure functions over recorded data ----
        .target(name: "Capabilities", dependencies: ["IPPCore", "Units"]),
        .target(name: "JobBuilder", dependencies: [
            "IPPCore", "Capabilities", "Imposition", "DeviceCalibration", "Units",
        ]),

        // ---- I/O edges ----
        .target(name: "IPPClient", dependencies: ["IPPCore"]),
        .target(name: "ESCL", dependencies: ["Units"]),
        .target(name: "DriverBackend", dependencies: ["JobBuilder", "Capabilities", "Imposition", "Units"]),
        .target(name: "PDFInspect", dependencies: ["Units"]),
        .target(name: "PDFWriter", dependencies: ["Imposition", "PDFInspect", "Units"],
                linkerSettings: [.linkedFramework("Vision")]),
        .target(name: "PrinterSession", dependencies: [
            "IPPCore", "IPPClient", "JobBuilder", "Capabilities",
        ]),
        .target(name: "Presets", dependencies: ["JobBuilder", "Imposition", "ESCL", "Units"]),

        // ---- Front ends ----
        .executableTarget(name: "primelinkctl", dependencies: [
            "IPPCore", "IPPClient", "ESCL", "Capabilities", "Imposition", "PDFInspect",
            "PDFWriter", "JobBuilder", "PrinterSession", "DeviceCalibration",
            "Presets", "DriverBackend", "Units",
        ]),
        .executableTarget(name: "PrimeLinkApp", dependencies: [
            "IPPCore", "IPPClient", "ESCL", "Capabilities", "Imposition", "PDFInspect",
            "PDFWriter", "JobBuilder", "PrinterSession", "DeviceCalibration",
            "Presets", "DriverBackend", "Units",
        ]),

        // ---- Test support ----
        // A plain target rather than a test target, so every test bundle can
        // share one copy of the fixture helpers.
        .target(name: "TestSupport", dependencies: ["IPPCore", "Capabilities"],
                path: "Tests/TestSupport"),

        // ---- Tests ----
        .testTarget(name: "UnitsTests", dependencies: ["TestSupport", "Units", "DeviceCalibration", "Imposition"]),
        .testTarget(name: "IPPCoreTests", dependencies: ["TestSupport", "IPPCore"]),
        .testTarget(name: "ImpositionTests", dependencies: ["TestSupport", "Imposition", "Units"]),
        .testTarget(name: "CapabilitiesTests", dependencies: ["TestSupport", "Capabilities", "IPPCore", "Units"]),
        .testTarget(name: "JobBuilderTests", dependencies: ["TestSupport", "JobBuilder"]),
        .testTarget(name: "PDFInspectTests", dependencies: ["TestSupport", "PDFInspect", "Units"]),
        .testTarget(name: "ESCLTests", dependencies: ["TestSupport", "ESCL", "Units"]),
        .testTarget(name: "PDFWriterTests", dependencies: ["TestSupport", "PDFWriter", "Imposition", "Units"]),
        .testTarget(name: "DriverBackendTests", dependencies: ["TestSupport", "DriverBackend", "JobBuilder", "Units"]),
        .testTarget(name: "PresetsTests", dependencies: ["TestSupport", "Presets", "JobBuilder", "Imposition", "ESCL", "Units"]),
    ]
)
