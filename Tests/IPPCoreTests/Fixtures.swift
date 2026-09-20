import Foundation

/// Locates the single shared fixture directory at the package root.
///
/// Resolved from `#filePath` rather than a copied SwiftPM resource, so the
/// 195 KB recorded response exists once in the repository instead of being
/// duplicated into every test bundle.
enum Fixture {
    static var directory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // IPPCoreTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // package root
            .appendingPathComponent("Fixtures")
    }

    static func data(_ name: String) throws -> Data {
        try Data(contentsOf: directory.appendingPathComponent(name))
    }

    /// The live Get-Printer-Attributes response recorded from the PrimeLink
    /// C9065 at 192.168.22.24.
    static let printerAttributesResponse = "get-printer-attributes.response.bin"
    static let printerAttributesRequest  = "get-printer-attributes.request.bin"
}
