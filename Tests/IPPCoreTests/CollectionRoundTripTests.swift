import Testing
import TestSupport
import Foundation
@testable import IPPCore

// A 1setOf collection — several `overrides`, say — is the one shape the codec
// had never been exercised on, because nothing in the app sent one until
// per-page media arrived.

@Suite("Collections on the wire")
struct CollectionRoundTripTests {

    private func message(with attribute: IPPAttribute) -> IPPMessage {
        IPPMessage(
            code: IPPOperation.printJob.rawValue,
            requestID: 1,
            groups: [
                IPPAttributeGroup(tag: .operationAttributes, attributes: [
                    IPPAttribute(name: "attributes-charset", value: .charset("utf-8")),
                ]),
                IPPAttributeGroup(tag: .jobAttributes, attributes: [attribute]),
            ])
    }

    private func override(pages: (Int, Int), source: String) -> IPPValue {
        .collection([
            IPPAttribute(name: "pages", value: IPPValue(
                tag: .rangeOfInteger,
                content: .range(lower: Int32(pages.0), upper: Int32(pages.1)))),
            IPPAttribute(name: "media-col", value: .collection([
                IPPAttribute(name: "media-source", value: .keyword(source)),
            ])),
        ])
    }

    @Test("a single collection round-trips")
    func singleCollection() throws {
        let original = message(with: IPPAttribute(
            name: "overrides", value: override(pages: (1, 1), source: "tray-3")))
        let bytes = try IPPEncoder.encode(original)
        let decoded = try IPPDecoder.decode(bytes)
        #expect(try IPPEncoder.encode(decoded) == bytes)
        #expect(decoded.jobAttributes?["overrides"]?.values.count == 1)
    }

    @Test("several collections in one attribute round-trip")
    func multipleCollections() throws {
        // Front cover and back cover in one job.
        let original = message(with: IPPAttribute(name: "overrides", values: [
            override(pages: (1, 1), source: "tray-3"),
            override(pages: (20, 20), source: "tray-3"),
        ]))
        let bytes = try IPPEncoder.encode(original)
        let decoded = try IPPDecoder.decode(bytes)

        let overrides = try #require(decoded.jobAttributes?["overrides"])
        #expect(overrides.values.count == 2, "both overrides must survive")

        for value in overrides.values {
            let members = try #require(value.collectionValue)
            #expect(members.contains { $0.name == "pages" })
            #expect(members.contains { $0.name == "media-col" })
        }
        #expect(try IPPEncoder.encode(decoded) == bytes, "re-encoding must be byte-exact")
    }

    @Test("a nested collection inside a repeated collection survives")
    func nestedInsideRepeated() throws {
        let original = message(with: IPPAttribute(name: "overrides", values: [
            override(pages: (1, 2), source: "tray-1"),
            override(pages: (9, 11), source: "tray-4"),
        ]))
        let decoded = try IPPDecoder.decode(try IPPEncoder.encode(original))
        let second = try #require(decoded.jobAttributes?["overrides"]?.values.last?.collectionValue)
        let mediaCol = try #require(second.first { $0.name == "media-col" })
        #expect(mediaCol.member("media-source")?.asString == "tray-4")

        let pages = try #require(second.first { $0.name == "pages" })
        #expect(pages.first?.rangeValue?.lower == 9)
        #expect(pages.first?.rangeValue?.upper == 11)
    }
}

@Suite("Replies that do not follow the letter of the spec")
struct DegenerateReplyTests {

    @Test("a group opening with a bare out-of-band marker is readable")
    func bareUnsupportedMarker() throws {
        // Captured from the real printer when it refused a multi-value
        // `overrides`: status 0x0001 with an unsupported-attributes group whose
        // only entry has a zero-length name and no preceding attribute.
        let data = try Fixture.data("degenerate-unsupported-reply.bin")
        let message = try IPPDecoder.decode(data)

        #expect(message.status == .successfulOkIgnoredOrSubstitutedAttributes)
        #expect(message.status.isSuccess)
        #expect(message.status.isSuccessWithChanges,
                "the caller must still learn the job was altered")
        #expect(message.unsupportedAttributes.count == 1)
        #expect(message.unsupportedAttributes[0].name.isEmpty)
        #expect(message.unsupportedAttributes[0].values.first?.tag == .unsupported)
    }

    @Test("it still re-encodes to the original bytes")
    func degenerateReplyRoundTrips() throws {
        let data = try Fixture.data("degenerate-unsupported-reply.bin")
        #expect(try IPPEncoder.encode(try IPPDecoder.decode(data)) == data)
    }
}
