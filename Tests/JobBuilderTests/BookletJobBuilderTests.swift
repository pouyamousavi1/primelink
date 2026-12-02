import Testing
import TestSupport
import Foundation
import IPPCore
import Capabilities
import Imposition
import DeviceCalibration
import Units
@testable import JobBuilder

private let calibration = DeviceCalibration.primeLinkC9065

private func request(
    pages: Int = 20,
    size: PaperSize = .a4,
    copies: Int = 1,
    colour: ColourChoice = .monochrome,
    tray: String? = nil,
    maxSheets: Int? = nil
) -> BookletRequest {
    var options = BookletOptions()
    if let maxSheets { options.maxSheetsPerSignature = maxSheets }
    return BookletRequest(
        documentName: "Handbook.pdf",
        pageCount: pages,
        sourcePageBox: size.portraitPoints,
        copies: copies,
        colour: colour,
        trayOverride: tray,
        options: options
    )
}

@Suite("Booklet job building against the live printer's capabilities")
struct BookletJobBuilderTests {

    @Test("an A4 booklet is accepted and routed to the A3 tray automatically")
    func a4BookletSucceeds() throws {
        let caps = try Fixture.liveCapabilities()
        let result = BookletJobBuilder.build(request(pages: 20), capabilities: caps, calibration: calibration)

        let job = try #require(try? result.get(), "expected the job to build")
        #expect(job.sheet == .a3, "an A4 booklet must print on A3")
        #expect(job.sourcePaper == .a4)
        #expect(job.tray.source == "tray-1", "the only tray that feeds A3 short-edge-first")
        #expect(job.tray.feed.canFold)
        #expect(job.totalSheets == 5)
        #expect(job.bookletCount == 1)
        #expect(job.jobs.count == 1)
    }

    @Test("the user never has to choose A3 — that is the whole point")
    func paperSizeIsDerivedNotAsked() throws {
        let caps = try Fixture.liveCapabilities()
        // The request names only the page size. Nothing in it mentions A3.
        let job = try #require(try? BookletJobBuilder.build(
            request(pages: 8), capabilities: caps, calibration: calibration).get())

        let mediaCol = try #require(job.jobs[0].attributes.first { $0.name == "media-col" })
        let size = try #require(mediaCol.member("media-size")?.first?.collectionValue)
        #expect(size.first { $0.name == "x-dimension" }?.asInt == 29700)
        #expect(size.first { $0.name == "y-dimension" }?.asInt == 42000)
        #expect(mediaCol.member("media-source")?.asString == "tray-1")
    }

    @Test("the job carries exactly the attributes measurement showed are safe")
    func attributeSet() throws {
        let caps = try Fixture.liveCapabilities()
        let job = try #require(try? BookletJobBuilder.build(
            request(), capabilities: caps, calibration: calibration).get())
        let names = Set(job.jobs[0].attributes.map(\.name))

        #expect(names.contains("media-col"))
        #expect(names.contains("sides"))
        #expect(names.contains("finishings"))
        #expect(names.contains("print-scaling"))

        // Each of these is omitted for a reason established by measurement.
        #expect(!names.contains("ipp-attribute-fidelity"),
                "advertised as supported but rejected in practice")
        #expect(!names.contains("media"), "conflicts with media-col")
        #expect(!names.contains("output-bin"), "no bin is identifiably the booklet tray")
        #expect(!names.contains("number-up"), "this printer refuses number-up above 1")
        #expect(!names.contains("orientation-requested"))

        let attrs = job.jobs[0].attributes
        #expect(attrs.first { $0.name == "sides" }?.asString == "two-sided-short-edge")
        #expect(attrs.first { $0.name == "finishings" }?.asInts == [13])
        #expect(attrs.first { $0.name == "print-scaling" }?.asString == "none")
    }

    @Test("an A5 booklet is refused, and the refusal says what to load where")
    func a5BookletIsRefusedWithARemedy() throws {
        let caps = try Fixture.liveCapabilities()
        let result = BookletJobBuilder.build(
            request(pages: 8, size: .a5), capabilities: caps, calibration: calibration)

        guard case .failure(let refusal) = result else {
            Issue.record("an A5 booklet should be refused — no tray feeds A4 short-edge-first")
            return
        }
        let blocker = try #require(refusal.blocking.first)
        #expect(blocker.code == .noShortEdgeTray)
        #expect(blocker.message.contains("A4"))
        #expect(blocker.message.contains("short-edge"))
        // It must name a concrete fix, not just complain.
        let remedy = try #require(blocker.remedy)
        #expect(remedy.contains("tray-2"), "tray 2 is empty and would take the stock: \(remedy)")
    }

    @Test("an unrecognised page size is refused rather than guessed at")
    func unrecognisedSizeRefused() throws {
        let caps = try Fixture.liveCapabilities()
        let odd = PointSize(width: 500, height: 700)
        let result = BookletJobBuilder.build(
            BookletRequest(documentName: "odd.pdf", pageCount: 8, sourcePageBox: odd),
            capabilities: caps, calibration: calibration)

        guard case .failure(let refusal) = result else {
            Issue.record("an unrecognised page size must not silently proceed")
            return
        }
        #expect(refusal.blocking.first?.code == .unrecognisedPageSize)
    }

    @Test("an A3 document is refused because no sheet is twice A3")
    func a3SourceRefused() throws {
        let caps = try Fixture.liveCapabilities()
        let result = BookletJobBuilder.build(
            request(pages: 8, size: .a3), capabilities: caps, calibration: calibration)
        guard case .failure(let refusal) = result else {
            Issue.record("an A3 booklet would need A2")
            return
        }
        #expect(refusal.blocking.first?.code == .noSheetSizeForPage)
    }

    @Test("a one-sheet booklet warns that it will fold but not staple")
    func singleSheetWarning() throws {
        let caps = try Fixture.liveCapabilities()
        let job = try #require(try? BookletJobBuilder.build(
            request(pages: 4), capabilities: caps, calibration: calibration).get())

        #expect(job.totalSheets == 1)
        let warning = try #require(job.findings.first { $0.code == .singleSheetWillNotStaple })
        #expect(warning.severity == .warning)
        #expect(warning.message.contains("at least 2"))
    }

    @Test("a two-sheet booklet raises no stapling warning")
    func twoSheetsStaplesFine() throws {
        let caps = try Fixture.liveCapabilities()
        let job = try #require(try? BookletJobBuilder.build(
            request(pages: 8), capabilities: caps, calibration: calibration).get())
        #expect(!job.findings.contains { $0.code == .singleSheetWillNotStaple })
    }

    @Test("choosing colour warns about the exhausted drums but does not block")
    func colourWarns() throws {
        let caps = try Fixture.liveCapabilities()
        let job = try #require(try? BookletJobBuilder.build(
            request(colour: .colour), capabilities: caps, calibration: calibration).get())

        let warning = try #require(job.findings.first { $0.code == .colourDegraded })
        #expect(warning.severity == .warning, "degraded colour is the user's call, not a blocker")
        #expect(warning.message.contains("Drum"))
        #expect(job.jobs[0].attributes.first { $0.name == "print-color-mode" }?.asString == "color")
    }

    @Test("mono does not raise the colour warning")
    func monoIsQuiet() throws {
        let caps = try Fixture.liveCapabilities()
        let job = try #require(try? BookletJobBuilder.build(
            request(colour: .monochrome), capabilities: caps, calibration: calibration).get())
        #expect(!job.findings.contains { $0.code == .colourDegraded })
        #expect(job.jobs[0].attributes.first { $0.name == "print-color-mode" }?.asString == "monochrome")
    }

    @Test("a long document becomes several booklets, one IPP job each")
    func longDocumentSplits() throws {
        let caps = try Fixture.liveCapabilities()
        // 200 pages = 50 sheets, over a 15-sheet limit. The limit is stated
        // here rather than inherited, so the test measures the splitting and
        // not the current default.
        let job = try #require(try? BookletJobBuilder.build(
            request(pages: 200, maxSheets: 15),
            capabilities: caps, calibration: calibration).get())

        #expect(job.bookletCount == 4)
        #expect(job.jobs.count == 4, "one IPP job per signature — 13 stitches per job")
        #expect(job.plan.signatures.map(\.sheetCount) == [13, 13, 12, 12])
        #expect(job.jobs.allSatisfy { $0.jobName.contains("booklet") })
        #expect(job.findings.contains { $0.code == .bookletSplitIntoSignatures })

        // Signature side ranges must tile the imposed PDF exactly once.
        let covered = job.jobs.flatMap { Array($0.sideRange) }.sorted()
        #expect(covered == Array(0 ..< job.plan.sides.count))
    }

    @Test("no sheet limit: a long document stays one booklet and warns past the stitcher")
    func unlimitedStaysOneBooklet() throws {
        let caps = try Fixture.liveCapabilities()
        let job = try #require(try? BookletJobBuilder.build(
            request(pages: 200, maxSheets: .max),
            capabilities: caps, calibration: calibration).get())
        #expect(job.bookletCount == 1)
        #expect(job.plan.signatures.map(\.sheetCount) == [50])
        #expect(job.findings.contains { $0.code == .overStapleCapacity })
    }

    @Test("padding to a multiple of four is reported, not silent")
    func blanksReported() throws {
        let caps = try Fixture.liveCapabilities()
        let job = try #require(try? BookletJobBuilder.build(
            request(pages: 21), capabilities: caps, calibration: calibration).get())
        #expect(job.plan.totalBlanks == 3)
        #expect(job.findings.contains { $0.code == .blankPagesAdded })
    }

    @Test("forcing a long-edge-fed tray warns instead of silently misprinting")
    func forcedBadTrayWarns() throws {
        let caps = try Fixture.liveCapabilities()
        let job = try #require(try? BookletJobBuilder.build(
            request(tray: "tray-3"), capabilities: caps, calibration: calibration).get())
        let warning = try #require(job.findings.first { $0.code == .trayCannotFold })
        #expect(warning.message.contains("long-edge-first"))
    }

    @Test("the printer's active errors are surfaced without blocking the job")
    func printerErrorsSurfaced() throws {
        let caps = try Fixture.liveCapabilities()
        let job = try #require(try? BookletJobBuilder.build(
            request(), capabilities: caps, calibration: calibration).get())
        let warning = try #require(job.findings.first { $0.code == .printerError })
        #expect(warning.message.contains("toner-empty-error"))
        #expect(warning.severity == .warning)
    }

    @Test("if the device ever starts imposing, the plan switches to passthrough")
    func passthroughWhenDeviceImposes() throws {
        let caps = try Fixture.liveCapabilities()
        var deviceImposes = calibration
        deviceImposes.deviceImposes = true

        let job = try #require(try? BookletJobBuilder.build(
            request(pages: 8), capabilities: caps, calibration: deviceImposes).get())
        #expect(job.plan.mode == .passthrough)
        #expect(job.plan.sides.isEmpty, "we must not impose on top of the device")
        #expect(job.plan.signatures.count == 1)
    }
}
