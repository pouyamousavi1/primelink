import Foundation
import IPPCore
import Capabilities

/// The recorded responses every test builds on, in one place.
///
/// They live once at the package root and are found by walking up from
/// `#filePath` rather than being copied in as SwiftPM resources, so the 195 KB
/// printer recording exists once in the repository instead of being duplicated
/// into each test bundle. This type replaces four near-identical copies of the
/// same helper that had begun to diverge.
public enum Fixture {
    public static var directory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // TestSupport
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // package root
            .appendingPathComponent("Fixtures")
    }

    public static func data(_ name: String) throws -> Data {
        try Data(contentsOf: directory.appendingPathComponent(name))
    }

    // MARK: - Named recordings

    /// A live Get-Printer-Attributes reply from the PrimeLink C9065.
    public static let printerAttributesResponse = "get-printer-attributes.response.bin"
    /// The request that produced it, for testing the encoder.
    public static let printerAttributesRequest = "get-printer-attributes.request.bin"
    /// The scanner's own capability document, over eSCL.
    public static let scannerCapabilities = "scanner-capabilities.xml"
    /// A reply that does not follow RFC 8010, captured when the printer refused
    /// a multi-value `overrides`.
    public static let degenerateUnsupportedReply = "degenerate-unsupported-reply.bin"

    // MARK: - Parsed conveniences

    public static func printerMessage() throws -> IPPMessage {
        try IPPDecoder.decode(try data(printerAttributesResponse))
    }

    /// Capabilities exactly as the real machine reported them.
    public static func liveCapabilities() throws -> PrinterCapabilities {
        try CapabilitiesParser.parse(try printerMessage())
    }
}
