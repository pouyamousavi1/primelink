import Testing
import Foundation
import Units
@testable import DriverBackend

@Suite("Additional driver finishing options")
struct ExtendedDriverOptionTests {
    @Test("driver punches map to the vendor patterns", arguments: [DriverPunch.swedish, .coil])
    func punches(punch: DriverPunch) {
        let request = DriverJobRequest(jobName: "p", punch: punch)
        #expect(request.needsDriver)
        #expect(DriverOptionBuilder.options(for: request)["XRPunchOption"]
            == (punch == .swedish ? "SwedishPunch" : "CoilPunch"))
        #expect(DriverOptionBuilder.options(for: DriverJobRequest(jobName: "p"))["XRPunchOption"] == nil)
    }

    @Test("gloss, blank skipping, mirror and banners force the driver route")
    func finishing() {
        let examples: [(DriverJobRequest, String, String)] = [
            (DriverJobRequest(jobName: "g", enhancedGloss: true), "XRGlossLevel", "Enhanced"),
            (DriverJobRequest(jobName: "s", skipBlankPages: true), "XRSkipBlankPages", "True"),
            (DriverJobRequest(jobName: "m", mirror: true), "MirrorPrint", "True"),
            (DriverJobRequest(jobName: "b", bannerSheet: true), "XRBannerSheet", "AtStart"),
            (DriverJobRequest(jobName: "q", squareFold: .normal), "XRSquareFoldOption", "Normal"),
            (DriverJobRequest(jobName: "t", trimBooklet: true), "XRTrimBooklet", "True"),
        ]
        for (request, key, value) in examples {
            #expect(request.needsDriver)
            #expect(DriverOptionBuilder.options(for: request)[key] == value)
        }
    }

    @Test("mailbox jobs are private and clamp their mailbox number", arguments: [-20, 0, 1, 3, 500, 501, Int.max])
    func mailbox(number: Int) {
        let request = DriverJobRequest(jobName: "store", jobType: .store(mailbox: number))
        let options = DriverOptionBuilder.options(for: request)
        #expect(request.needsDriver)
        #expect(options["XRJobType"] == "StoreInFolder")
        #expect(options["XRJobMailbox"] == String(max(1, min(500, number))))
        #expect(options["XRStoreFileInFolderOptions"] == "Private")
        let queue = DriverQueue(name: "q", deviceURI: "", modelName: "", options: ["XRJobMailbox": []], defaults: [:])
        #expect(DriverJobRunner().unsupportedOptions(options, on: queue).isEmpty)
    }

    @Test("covers print the document unless blank inserts are requested")
    func coverImaging() {
        for trays in [("tray-1" as String?, nil as String?), (nil, "tray-3"), ("tray-1", "tray-3")] {
            let request = DriverJobRequest(jobName: "c", frontCoverTray: trays.0, backCoverTray: trays.1)
            let imaged = DriverOptionBuilder.options(for: request)
            #expect(imaged["XRFrontCoverKind"] == "ImagedFront")
            #expect(imaged["XRBackCoverKind"] == "ImagedFrontAndBack")
            var blank = request
            blank.blankCovers = true
            #expect(blank.needsDriver)
            let options = DriverOptionBuilder.options(for: blank)
            #expect(options["XRFrontCoverKind"] == "Blank")
            #expect(options["XRBackCoverKind"] == "Blank")
        }
        #expect(!DriverJobRequest(jobName: "c", blankCovers: true).needsDriver)
    }

    @Test("banner defaults are explicit and incompatible jobs always suppress it")
    func banners() {
        #expect(DriverOptionBuilder.options(for: DriverJobRequest(jobName: "b"))["XRBannerSheet"] == "None")
        for jobType in [DriverJobType.secure(passcode: "1234"), .delayed(at: Date())] {
            let request = DriverJobRequest(jobName: "b", jobType: jobType, bannerSheet: true)
            #expect(request.needsDriver)
            #expect(DriverOptionBuilder.options(for: request)["XRBannerSheet"] == "None")
        }
        for fold in DriverFold.allCases where fold != .none {
            let request = DriverJobRequest(jobName: "b", fold: fold, bannerSheet: true)
            #expect(DriverOptionBuilder.options(for: request)["XRBannerSheet"] == "None")
        }
    }

    @Test("OHCF trays force the driver and map to InputSlot", arguments: ["tray-6", "tray-7"])
    func feederTray(tray: String) {
        let request = DriverJobRequest(jobName: "t", tray: tray)
        #expect(request.needsDriver)
        #expect(DriverOptionBuilder.options(for: request)["InputSlot"] == (tray == "tray-6" ? "Tray6" : "Tray7"))
    }

    @Test("request equality and hashing include every stored field")
    func requestIdentity() {
        let base = DriverJobRequest(jobName: "identity")
        let changes: [(inout DriverJobRequest) -> Void] = [
            { $0.jobName = "other" }, { $0.copies = 2 }, { $0.colour = true },
            { $0.duplex = false }, { $0.paper = .a3 }, { $0.tray = "tray-1" },
            { $0.jobType = .store(mailbox: 3) }, { $0.fold = .cFoldInside },
            { $0.squareFold = .normal }, { $0.trimBooklet = true }, { $0.bookletLayout = true },
            { $0.frontCoverTray = "tray-1" }, { $0.backCoverTray = "tray-2" },
            { $0.separatorsAfterEachSet = true }, { $0.separatorTray = "tray-3" },
            { $0.imageShift = (Points(1), Points(0)) }, { $0.imageShift = (Points(0), Points(1)) },
            { $0.accounting = AccountingIdentity(system: "XSA") }, { $0.punch = .coil },
            { $0.enhancedGloss = true }, { $0.skipBlankPages = true }, { $0.mirror = true },
            { $0.bannerSheet = true }, { $0.blankCovers = true },
        ]
        var requests: Set<DriverJobRequest> = [base]
        for change in changes {
            var modified = base
            change(&modified)
            #expect(modified != base)
            requests.insert(modified)
        }
        #expect(requests.count == changes.count + 1)
        #expect(base == DriverJobRequest(jobName: "identity"))
        #expect(base.hashValue == DriverJobRequest(jobName: "identity").hashValue)
    }
}
