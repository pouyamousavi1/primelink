// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Booklet",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "bookletctl", targets: ["bookletctl"]),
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
        .target(name: "PDFWriter", dependencies: ["Imposition", "PDFInspect", "Units"]),
        .target(name: "PrinterSession", dependencies: [
            "IPPCore", "IPPClient", "JobBuilder", "Capabilities",
        ]),
        .target(name: "Presets", dependencies: ["JobBuilder", "Imposition", "ESCL", "Units"]),

        // ---- Front ends ----
        .executableTarget(name: "bookletctl", dependencies: [
            "IPPCore", "IPPClient", "ESCL", "Capabilities", "Imposition", "PDFInspect",
            "PDFWriter", "JobBuilder", "PrinterSession", "DeviceCalibration",
            "Presets", "DriverBackend", "Units",
        ]),
        .executableTarget(name: "PrimeLinkApp", dependencies: [
            "IPPCore", "IPPClient", "ESCL", "Capabilities", "Imposition", "PDFInspect",
            "PDFWriter", "JobBuilder", "PrinterSession", "DeviceCalibration",
            "Presets", "DriverBackend", "Units",
        ]),

        // ---- Tests ----
        .testTarget(name: "UnitsTests", dependencies: ["Units", "DeviceCalibration", "Imposition"]),
        .testTarget(name: "IPPCoreTests", dependencies: ["IPPCore"]),
        .testTarget(name: "ImpositionTests", dependencies: ["Imposition", "Units"]),
        .testTarget(name: "CapabilitiesTests", dependencies: ["Capabilities", "IPPCore", "Units"]),
        .testTarget(name: "JobBuilderTests", dependencies: ["JobBuilder"]),
        .testTarget(name: "PDFInspectTests", dependencies: ["PDFInspect", "Units"]),
        .testTarget(name: "ESCLTests", dependencies: ["ESCL", "Units"]),
        .testTarget(name: "PDFWriterTests", dependencies: ["PDFWriter", "Imposition", "Units"]),
        .testTarget(name: "DriverBackendTests", dependencies: ["DriverBackend", "JobBuilder", "Units"]),
        .testTarget(name: "PresetsTests", dependencies: ["Presets", "JobBuilder", "Imposition", "ESCL", "Units"]),
    ]
)
