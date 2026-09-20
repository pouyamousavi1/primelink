import Testing
import TestSupport
import Foundation
@testable import IPPCore

// The decisive codec tests. Everything downstream — Capabilities, JobBuilder,
// the whole app — is built on the assumption that these bytes are understood
// exactly. If the round-trip is not byte-identical, nothing else can be trusted.

@Suite("IPP codec against the live printer's recorded response")
struct RoundTripTests {

    @Test("the recorded response decodes")
    func decodes() throws {
        let data = try Fixture.data(Fixture.printerAttributesResponse)
        let message = try IPPDecoder.decode(data)

        #expect(message.versionMajor == 2)
        #expect(message.versionMinor == 0)
        #expect(message.requestID == 1)
        #expect(message.status == .successfulOk)
        #expect(message.status.isSuccess)
        #expect(!message.status.isSuccessWithChanges)
        #expect(message.printerAttributes != nil)
        #expect(message.trailingData.isEmpty)
    }

    @Test("re-encoding reproduces the original bytes exactly")
    func roundTripIsByteExact() throws {
        let original = try Fixture.data(Fixture.printerAttributesResponse)
        let message = try IPPDecoder.decode(original)
        let reencoded = try IPPEncoder.encode(message)

        #expect(reencoded.count == original.count,
                "length differs: re-encoded \(reencoded.count) vs original \(original.count)")

        if reencoded != original {
            // Pinpoint the first divergence, so a failure is diagnosable rather
            // than just "195771 bytes differ".
            let a = [UInt8](original), b = [UInt8](reencoded)
            let firstDiff = zip(a, b).enumerated().first { $0.element.0 != $0.element.1 }?.offset
            Issue.record("first differing byte at offset \(firstDiff.map(String.init) ?? "n/a")")
        }
        #expect(reencoded == original)
    }

    @Test("the request encoder reproduces the recorded request")
    func requestRoundTrip() throws {
        let original = try Fixture.data(Fixture.printerAttributesRequest)
        let message = try IPPDecoder.decode(original)
        #expect(message.operation == .getPrinterAttributes)
        #expect(try IPPEncoder.encode(message) == original)
    }
}

@Suite("Facts the design depends on, read back out of the recorded response")
struct DeviceFactTests {

    private func attributes() throws -> IPPAttributeGroup {
        let message = try IPPDecoder.decode(try Fixture.data(Fixture.printerAttributesResponse))
        return try #require(message.printerAttributes)
    }

    @Test("identifies as a PrimeLink C9065")
    func identity() throws {
        let attrs = try attributes()
        #expect(attrs["printer-make-and-model"]?.asString == "FUJI XEROX PrimeLink C9065")
    }

    @Test("booklet-maker finishing (enum 13) is supported")
    func bookletMakerSupported() throws {
        let attrs = try attributes()
        let finishings = try #require(attrs["finishings-supported"]).asInts
        #expect(finishings.contains(13), "booklet-maker must be advertised")
        #expect(!finishings.contains(8), "saddle-stitch (8) is deliberately not advertised")
        #expect(finishings.contains(10), "fold, the fallback if 13 also imposes")
    }

    @Test("the printer will not N-up, so imposition is ours unless 13 does it")
    func numberUpIsOne() throws {
        let attrs = try attributes()
        #expect(try #require(attrs["number-up-supported"]).asInt == 1)
    }

    @Test("PDF is accepted and preferred; PostScript is not offered")
    func documentFormats() throws {
        let attrs = try attributes()
        let formats = try #require(attrs["document-format-supported"]).asStrings
        #expect(formats.contains("application/pdf"))
        #expect(!formats.contains("application/postscript"))
        #expect(attrs["document-format-preferred"]?.asString == "application/pdf")
        #expect(try #require(attrs["compression-supported"]).asStrings == ["none"])
    }

    @Test("short-edge duplex is available, as booklet folding requires")
    func sidesSupported() throws {
        let attrs = try attributes()
        let sides = try #require(attrs["sides-supported"]).asStrings
        #expect(sides.contains("two-sided-short-edge"))
        #expect(sides.contains("two-sided-long-edge"))
    }

    @Test("A3 is loaded in tray-1 and fed short-edge-first")
    func a3IsInTrayOneShortEdge() throws {
        let attrs = try attributes()
        let ready = try #require(attrs["media-col-ready"]).asCollections
        #expect(!ready.isEmpty)

        // Find the entry whose media-size is A3 (29700 x 42000 hundredths of mm).
        let a3 = ready.first { entry in
            guard let size = entry.first(where: { $0.name == "media-size" })?.first?.collectionValue
            else { return false }
            let x = size.first { $0.name == "x-dimension" }?.asInt
            let y = size.first { $0.name == "y-dimension" }?.asInt
            return x == 29700 && y == 42000
        }
        let entry = try #require(a3, "no ready media reports A3")
        #expect(entry.first { $0.name == "media-source" }?.asString == "tray-1")

        let props = entry.first { $0.name == "media-source-properties" }?.first?.collectionValue
        let feed = props?.first { $0.name == "media-source-feed-direction" }?.asString
        #expect(feed == "short-edge-first", "folding requires SEF; tray-1 must feed A3 short edge first")
    }

    @Test("media-col-database decodes — the attribute macOS ipptool could not render")
    func mediaColDatabaseDecodes() throws {
        let attrs = try attributes()
        let db = try #require(attrs["media-col-database"], "media-col-database absent").asCollections
        #expect(db.count > 100, "expected a large media database, got \(db.count) entries")

        // Every entry should at least name a media-size collection.
        let withSize = db.filter { entry in
            entry.contains { $0.name == "media-size" }
        }
        #expect(withSize.count == db.count)
    }

    @Test("Validate-Job is supported, giving a no-paper dry run")
    func validateJobSupported() throws {
        let attrs = try attributes()
        let ops = try #require(attrs["operations-supported"]).asInts
        #expect(ops.contains(Int(IPPOperation.validateJob.rawValue)))
        #expect(ops.contains(Int(IPPOperation.printJob.rawValue)))
        #expect(ops.contains(Int(IPPOperation.getJobAttributes.rawValue)))
    }

    @Test("multiple documents per job is unavailable, so one job per signature")
    func multipleDocumentJobsUnsupported() throws {
        let attrs = try attributes()
        #expect(try #require(attrs["multiple-document-jobs-supported"]).asBool == false)
    }

    @Test("job-pages-per-set exists — the candidate for device-side division")
    func jobPagesPerSet() throws {
        let attrs = try attributes()
        #expect(attrs["job-pages-per-set-supported"]?.asBool == true)
        let accepted = try #require(attrs["job-creation-attributes-supported"]).asStrings
        #expect(accepted.contains("job-pages-per-set"))
        // The attributes the job builder intends to send must all be accepted.
        for required in ["media-col", "sides", "finishings", "print-scaling",
                         "print-color-mode", "copies", "sheet-collate",
                         "multiple-document-handling", "ipp-attribute-fidelity", "job-name"] {
            #expect(accepted.contains(required), "\(required) is not in job-creation-attributes-supported")
        }
    }

    @Test("all four media margins are 4.1 mm and there is no borderless mode")
    func margins() throws {
        let attrs = try attributes()
        for side in ["top", "bottom", "left", "right"] {
            let m = try #require(attrs["media-\(side)-margin-supported"]).asInts
            #expect(m == [410], "media-\(side)-margin-supported was \(m)")
        }
    }
}
