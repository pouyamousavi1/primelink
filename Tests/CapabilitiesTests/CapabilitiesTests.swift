import Testing
import TestSupport
import Foundation
import IPPCore
import Units
@testable import Capabilities

@Suite("Parsing the live printer's capabilities")
struct CapabilitiesParsingTests {

    private func capabilities() throws -> PrinterCapabilities {
        let message = try IPPDecoder.decode(try Fixture.data(Fixture.printerAttributesResponse))
        return try CapabilitiesParser.parse(message)
    }

    @Test("identity and state")
    func identity() throws {
        let c = try capabilities()
        #expect(c.makeAndModel == "FUJI XEROX PrimeLink C9065")
        #expect(c.uuid == "11fe2630-1dd2-11b2-af7a-1c7d224bc77e")
        #expect(c.isAcceptingJobs)
        #expect(c.supportsBookletMaker())
        #expect(c.maxCopies == 9999)
        #expect(c.numberUpSupported == [1])
    }

    @Test("tray 1 holds A3 short-edge-first, so it can fold")
    func trayOne() throws {
        let c = try capabilities()
        let tray1 = try #require(c.trays.first { $0.source == "tray-1" })
        #expect(tray1.paper == .a3)
        #expect(tray1.feed == .shortEdgeFirst)
        #expect(tray1.feed.canFold)
        #expect(!tray1.isUnavailable)
        #expect(tray1.canSupply(.a3))
        #expect(tray1.levelPercent != nil, "level should come from printer-input-tray")
    }

    @Test("tray 3 holds A4 long-edge-first, so it cannot fold")
    func trayThree() throws {
        let c = try capabilities()
        let tray3 = try #require(c.trays.first { $0.source == "tray-3" })
        #expect(tray3.paper == .a4)
        #expect(tray3.feed == .longEdgeFirst)
        #expect(!tray3.feed.canFold)
        #expect(!tray3.canSupply(.a4), "right paper, wrong feed — must not be offered for folding")
    }

    @Test("tray 4 is recovered even though media-col-ready omits it")
    func trayFourIsRecovered() throws {
        let c = try capabilities()
        // The firmware reports tray 4's media type as "Other", which has no IPP
        // keyword, so it never appears in media-col-ready. It still feeds, so the
        // parser reconstructs it from printer-input-tray.
        let tray4 = try #require(c.trays.first { $0.source == "tray-4" },
                                 "tray-4 must be recovered from printer-input-tray")
        #expect(tray4.readyListOmitsIt)
        #expect(tray4.paper == .a4)
        #expect(tray4.feed == .longEdgeFirst, "derived from the feed/cross-feed dimensions")
    }

    @Test("tray 2 is reported as empty")
    func trayTwoIsEmpty() throws {
        let c = try capabilities()
        let tray2 = try #require(c.trays.first { $0.source == "tray-2" })
        #expect(tray2.isUnavailable)
        #expect(c.emptyTrays.contains { $0.source == "tray-2" })
    }

    @Test("exactly one tray can currently produce an A3 booklet")
    func onlyTrayOneCanFoldA3() throws {
        let c = try capabilities()
        let capable = c.traysThatCanFold(.a3)
        #expect(capable.map(\.source) == ["tray-1"])
    }

    @Test("no tray can produce an A4 booklet, and the reason is feed direction")
    func a4BookletIsCurrentlyImpossible() throws {
        let c = try capabilities()
        #expect(c.traysThatCanFold(.a4).isEmpty,
                "an A5-on-A4 booklet needs A4 loaded short-edge-first")

        // The useful thing to tell the user is which trays hold the paper but
        // feed it the wrong way.
        let wrongFeed = c.traysWithRightPaperWrongFeed(.a4).map(\.source).sorted()
        #expect(wrongFeed == ["tray-3", "tray-4"])
    }

    @Test("colour is flagged as degraded, naming the exhausted parts")
    func colourDegraded() throws {
        let c = try capabilities()
        #expect(c.colourIsDegraded)
        let parts = c.exhaustedColourParts
        #expect(parts.count == 3, "all three colour drums read 0%: \(parts)")
        #expect(parts.allSatisfy { $0.contains("Drum") })
    }

    @Test("error-class state reasons are separated from routine chatter")
    func errorReasons() throws {
        let c = try capabilities()
        #expect(c.errorReasons.contains("toner-empty-error"))
        #expect(c.errorReasons.contains("opc-life-over-error"))
        #expect(!c.errorReasons.contains("media-low-report"),
                "a low-paper report is not an error and must not read as one")
    }

    @Test("the attributes the job builder sends are all in the accept-list")
    func acceptListCoversOurJob() throws {
        let c = try capabilities()
        for name in ["media-col", "sides", "finishings", "print-scaling",
                     "print-color-mode", "copies", "sheet-collate",
                     "multiple-document-handling", "job-name"] {
            #expect(c.jobCreationAttributes.contains(name), "\(name) missing from accept-list")
        }
    }

    @Test("PDF is accepted, PostScript is not")
    func formats() throws {
        let c = try capabilities()
        #expect(c.documentFormats.contains("application/pdf"))
        #expect(!c.documentFormats.contains("application/postscript"))
    }
}
