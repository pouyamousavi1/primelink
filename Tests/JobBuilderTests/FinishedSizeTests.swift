import Testing
import TestSupport
import Foundation
import Capabilities
import Imposition
import DeviceCalibration
import Units
@testable import JobBuilder

private let calibration = DeviceCalibration.primeLinkC9065

@Suite("Choosing the finished booklet size")
struct FinishedSizeTests {

    private func request(
        pages: Int = 8,
        source: PointSize,
        boxes: [PointSize] = [],
        finished: PaperSize? = nil
    ) -> BookletRequest {
        BookletRequest(
            documentName: "Doc", pageCount: pages, sourcePageBox: source,
            pageBoxes: boxes, finishedSize: finished)
    }

    @Test("a Letter PDF becomes an A4 booklet on A3 — the case refused today")
    func letterBecomesA4Booklet() throws {
        let caps = try Fixture.liveCapabilities()
        let result = BookletJobBuilder.build(
            request(source: PaperSize.letter.portraitPoints, finished: .a4),
            capabilities: caps, calibration: calibration)

        let job = try #require(try? result.get(), "a Letter source should now be accepted")
        #expect(job.finishedPaper == .a4)
        #expect(job.sheet == .a3, "an A4 booklet prints on A3 regardless of the source size")
        #expect(job.tray.source == "tray-1")
        #expect(job.summary.contains("A4 booklet on A3"))
    }

    @Test("without a finished size, Letter still needs Ledger and is refused")
    func letterWithoutChoiceNeedsLedger() throws {
        let caps = try Fixture.liveCapabilities()
        let result = BookletJobBuilder.build(
            request(source: PaperSize.letter.portraitPoints),
            capabilities: caps, calibration: calibration)

        // Letter classifies fine; its booklet sheet is Ledger, which is not loaded.
        guard case .failure(let refusal) = result else {
            Issue.record("expected a refusal — no tray holds Ledger short-edge-first")
            return
        }
        #expect(refusal.blocking.first?.code == .noShortEdgeTray)
    }

    @Test("the resize is reported with the real factor, not hidden")
    func resizeIsReported() throws {
        let caps = try Fixture.liveCapabilities()
        let job = try #require(try? BookletJobBuilder.build(
            request(source: PaperSize.letter.portraitPoints, finished: .a4),
            capabilities: caps, calibration: calibration).get())

        let finding = try #require(job.findings.first { $0.code == .pagesResized })
        #expect(finding.message.contains("97%"), "got: \(finding.message)")
        #expect(finding.message.contains("A4"))
        #expect(finding.message.contains("A3"))
    }

    @Test("a document already the finished size raises no resize note")
    func noNoteWhenNothingChanges() throws {
        let caps = try Fixture.liveCapabilities()
        let job = try #require(try? BookletJobBuilder.build(
            request(source: PaperSize.a4.portraitPoints, finished: .a4),
            capabilities: caps, calibration: calibration).get())
        #expect(!job.findings.contains { $0.code == .pagesResized })
    }

    @Test("an unrecognised page size is accepted once a finished size is chosen")
    func unrecognisedSizeBecomesPrintable() throws {
        let caps = try Fixture.liveCapabilities()
        let odd = PointSize(width: 500, height: 700)
        let job = try #require(try? BookletJobBuilder.build(
            request(source: odd, finished: .a4),
            capabilities: caps, calibration: calibration).get(),
            "an odd size should be scalable rather than refused")

        let warning = try #require(job.findings.first { $0.code == .unrecognisedPageSize })
        #expect(warning.severity == .warning, "it is a note now, not a blocker")
        #expect(warning.remedy?.contains("A4") == true)
    }

    @Test("an unrecognised size with no choice is still refused, and says what to do")
    func unrecognisedSizeStillRefusedWithoutChoice() throws {
        let caps = try Fixture.liveCapabilities()
        let result = BookletJobBuilder.build(
            request(source: PointSize(width: 500, height: 700)),
            capabilities: caps, calibration: calibration)

        guard case .failure(let refusal) = result else {
            Issue.record("expected a refusal"); return
        }
        let blocker = try #require(refusal.blocking.first)
        #expect(blocker.code == .unrecognisedPageSize)
        #expect(blocker.remedy?.contains("finished booklet size") == true,
                "the remedy should point at the new control: \(blocker.remedy ?? "")")
    }

    @Test("a mixed-size document is accepted and each page fitted individually")
    func mixedSizesAccepted() throws {
        let caps = try Fixture.liveCapabilities()
        let boxes = [
            PaperSize.a4.portraitPoints, PaperSize.a4.portraitPoints,
            PaperSize.a5.portraitPoints, PaperSize.letter.portraitPoints,
        ]
        let job = try #require(try? BookletJobBuilder.build(
            request(pages: 4, source: PaperSize.a4.portraitPoints,
                    boxes: boxes, finished: .a4),
            capabilities: caps, calibration: calibration).get())

        let finding = try #require(job.findings.first { $0.code == .pagesResized })
        #expect(finding.message.contains("mixes page sizes"))
        #expect(finding.message.contains("Nothing is cropped"))

        // Each page really does get its own factor.
        var scales: [Int: Double] = [:]
        for placement in job.plan.sides.flatMap(\.placements) {
            if let n = placement.sourcePage { scales[n] = placement.pageScale }
        }
        #expect(scales[1] == 1.0)
        #expect(scales[3]! > 1.4, "the A5 page grows")
        #expect(scales[4]! < 1.0, "the Letter page shrinks")
    }

    @Test("A5 booklets are still refused for the right reason — no SEF A4 tray")
    func a5StillNeedsTheRightPaper() throws {
        let caps = try Fixture.liveCapabilities()
        let result = BookletJobBuilder.build(
            request(source: PaperSize.a4.portraitPoints, finished: .a5),
            capabilities: caps, calibration: calibration)

        guard case .failure(let refusal) = result else {
            Issue.record("A5 booklets need A4 loaded short-edge-first"); return
        }
        let blocker = try #require(refusal.blocking.first)
        #expect(blocker.code == .noShortEdgeTray)
        #expect(blocker.remedy?.contains("tray-2") == true)
    }

    @Test("the real page box is used, not the classified one")
    func realPageBoxSurvives() throws {
        let caps = try Fixture.liveCapabilities()
        // Slightly off A4, inside the classifier's 3 pt tolerance.
        let slightlyOff = PointSize(width: 593, height: 840)
        let job = try #require(try? BookletJobBuilder.build(
            request(source: slightlyOff, finished: .a4),
            capabilities: caps, calibration: calibration).get())

        // Previously this was snapped to exactly A4 before imposition.
        #expect(job.plan.sourcePageBox == slightlyOff.portrait)
        let scale = job.plan.sides[0].placements[0].pageScale
        #expect(scale > 1.0, "a page slightly smaller than A4 is scaled up to fill it")
    }
}
