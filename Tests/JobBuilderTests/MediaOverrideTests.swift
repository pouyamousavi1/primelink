import Testing
import TestSupport
import Foundation
import IPPCore
import Capabilities
import Units
@testable import JobBuilder

@Suite("Pages on different paper")
struct MediaOverrideTests {

    private func caps() throws -> PrinterCapabilities { try Fixture.liveCapabilities() }

    @Test("both covers share one override, because two are refused")
    func coversAreOneOverride() throws {
        let override = try #require(MediaOverride.covers(
            front: true, back: true, pageCount: 20,
            tray: "tray-3", mediaType: "stationery-heavyweight"))

        #expect(override.pageRanges == [1 ... 1, 20 ... 20])

        let attribute = try #require(override.attribute(capabilities: try caps()))
        #expect(attribute.name == "overrides")
        #expect(attribute.values.count == 1, "one collection — two would be rejected")

        let members = try #require(attribute.first?.collectionValue)
        let pages = try #require(members.first { $0.name == "pages" })
        #expect(pages.values.count == 2, "both ranges live inside the single override")
        #expect(pages.values[0].rangeValue?.lower == 1)
        #expect(pages.values[1].rangeValue?.lower == 20)
    }

    @Test("a front-only cover names one page")
    func frontOnly() throws {
        let override = try #require(MediaOverride.covers(
            front: true, back: false, pageCount: 20, tray: "tray-3"))
        #expect(override.pageRanges == [1 ... 1])
    }

    @Test("a one-page document has no distinct back cover")
    func singlePageHasNoBack() throws {
        let override = try #require(MediaOverride.covers(
            front: true, back: true, pageCount: 1, tray: "tray-3"))
        #expect(override.pageRanges == [1 ... 1], "page 1 must not be listed twice")
    }

    @Test("asking for no covers produces nothing")
    func noCovers() {
        #expect(MediaOverride.covers(front: false, back: false, pageCount: 20) == nil)
        #expect(MediaOverride.covers(front: true, back: true, pageCount: 0) == nil)
    }

    @Test("an override with no media to apply is dropped rather than sent empty")
    func emptyOverrideIsDropped() throws {
        let override = MediaOverride(pageRanges: [1 ... 1])
        #expect(override.isEmpty)
        #expect(override.attribute(capabilities: try caps()) == nil)
    }

    @Test("a media type the printer does not know is left out")
    func unknownMediaTypeOmitted() throws {
        let override = MediaOverride(
            pageRanges: [1 ... 1], tray: "tray-3", mediaType: "unobtainium")
        let attribute = try #require(override.attribute(capabilities: try caps()))
        let media = try #require(attribute.first?.collectionValue?
            .first { $0.name == "media-col" }?.first?.collectionValue)
        #expect(media.contains { $0.name == "media-source" })
        #expect(!media.contains { $0.name == "media-type" },
                "an unsupported type must not be sent")
    }

    @Test("a job with covers carries exactly one overrides attribute")
    func jobCarriesOneOverride() throws {
        let capabilities = try caps()
        let request = PlainJobRequest(
            documentName: "Report", pageCount: 20,
            sourcePageBox: PaperSize.a4.portraitPoints,
            mediaOverride: MediaOverride.covers(
                front: true, back: true, pageCount: 20,
                tray: "tray-3", mediaType: "cardstock"))

        let job = try #require(try? PlainJobBuilder.build(
            request, capabilities: capabilities).get())
        let overrides = job.attributes.filter { $0.name == "overrides" }
        #expect(overrides.count == 1)
        #expect(overrides[0].values.count == 1)
    }

    @Test("content optimisation reaches the job")
    func contentOptimise() throws {
        let request = PlainJobRequest(
            documentName: "Photos", pageCount: 4,
            sourcePageBox: PaperSize.a4.portraitPoints,
            contentOptimise: "graphics")
        let job = try #require(try? PlainJobBuilder.build(
            request, capabilities: try caps()).get())
        #expect(job.attributes.first { $0.name == "print-content-optimize" }?.asString == "graphics")
    }

    @Test("the summary reads as something a person would say")
    func summaryIsLegible() {
        let covers = MediaOverride.covers(
            front: true, back: true, pageCount: 20,
            tray: "tray-3", mediaType: "stationery-heavyweight")!
        #expect(covers.summary.contains("1, 20"))
        #expect(covers.summary.contains("stationery heavyweight"))
        #expect(covers.summary.contains("tray-3"))

        let range = MediaOverride(pageRanges: [5 ... 8], tray: "tray-1")
        #expect(range.summary.contains("5–8"))
    }
}
