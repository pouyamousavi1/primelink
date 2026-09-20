import Foundation
import IPPCore
import Capabilities

enum Fixture {
    static var directory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
    }
    static func data(_ name: String) throws -> Data {
        try Data(contentsOf: directory.appendingPathComponent(name))
    }

    /// Capabilities as the real PrimeLink C9065 reported them.
    static func liveCapabilities() throws -> PrinterCapabilities {
        let message = try IPPDecoder.decode(try data("get-printer-attributes.response.bin"))
        return try CapabilitiesParser.parse(message)
    }
}
