import Testing
import TestSupport
import IPPCore
import Units
@testable import JobBuilder

@Suite("Envelopes and extra-long bypass paper")
struct BypassPaperTests {
    private func request(_ paper: PaperSize, staple: StapleOption = .none) -> PlainJobRequest {
        PlainJobRequest(documentName: "Bypass", pageCount: 2, sourcePageBox: PaperSize.a4.portraitPoints,
                        staple: staple, tray: "tray-3", paperOverride: paper)
    }

    @Test("C5 overrides the selected tray and carries explicit dimensions")
    func envelope() throws {
        let job = try PlainJobBuilder.build(request(.c5), capabilities: Fixture.liveCapabilities()).get()
        #expect(job.paper == .c5)
        #expect(!job.attributes.contains { $0.name == "media" })
        let media = try #require(job.attributes.first { $0.name == "media-col" }?.first?.collectionValue)
        #expect(media.first { $0.name == "media-source" }?.asString == "manual")
        let size = try #require(media.first { $0.name == "media-size" }?.first?.collectionValue)
        #expect(size.first { $0.name == "x-dimension" }?.asInt == 16200)
        #expect(size.first { $0.name == "y-dimension" }?.asInt == 22900)
        #expect(job.findings.contains { $0.code == .bypassTrayRequired })
        #expect(job.findings.contains { $0.code == .envelopeLoading && $0.message.contains("flap open") })
    }

    @Test("sheets outside either bypass dimension are refused", arguments: [
        PaperSize.custom(widthMM: 90, heightMM: 140),
        .custom(widthMM: 331, heightMM: 300),
        .custom(widthMM: 210, heightMM: 661),
        .custom(widthMM: 210, heightMM: 147),
    ])
    func outsideRange(_ paper: PaperSize) throws {
        let result = PlainJobBuilder.build(request(paper), capabilities: try Fixture.liveCapabilities())
        guard case .failure(let refusal) = result else { Issue.record("expected refusal"); return }
        #expect(refusal.blocking.contains { $0.code == .bypassSizeOutOfRange })
    }

    @Test("330 by 660 mm carries the XLS handling warning")
    func extraLong() throws {
        let paper = PaperSize.custom(widthMM: 330, heightMM: 660)
        let job = try PlainJobBuilder.build(request(paper), capabilities: Fixture.liveCapabilities()).get()
        #expect(job.paper == paper)
        #expect(job.findings.contains { $0.code == .extraLongSheet && $0.severity == .warning })
    }

    @Test("XLS stapling and punching are blocked")
    func noXLSFinishing() throws {
        var r = request(.custom(widthMM: 330, heightMM: 660), staple: .topLeft)
        let caps = try Fixture.liveCapabilities()
        for punch in [false, true] {
            if punch { r.staple = .none; r.punch = .dualLeft }
            guard case .failure(let refusal) = PlainJobBuilder.build(r, capabilities: caps) else {
                Issue.record("XLS finishing must be refused"); continue
            }
            #expect(refusal.blocking.contains { $0.code == .extraLongSheet })
        }
    }

    @Test("the advertised maximum and minimum remain usable")
    func endpoints() throws {
        for paper in [PaperSize.custom(widthMM: 100, heightMM: 148), .custom(widthMM: 330.2, heightMM: 660.4)] {
            #expect(paper.fitsBypass)
            _ = try PlainJobBuilder.build(request(paper), capabilities: Fixture.liveCapabilities()).get()
        }
        #expect(PaperSize.number10.ippKeyword == "custom_104.8x241.3mm")
        #expect(PaperSize.custom(widthMM: 210, heightMM: 660).ippKeyword == "custom_210x660mm")
    }
}
