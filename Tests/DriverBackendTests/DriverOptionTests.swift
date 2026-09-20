import Testing
import Foundation
import Units
@testable import DriverBackend

@Suite("Choosing between the two routes")
struct RouteSelectionTests {

    @Test("an ordinary job does not need the driver")
    func ordinaryJobStaysOnIPP() {
        let request = DriverJobRequest(jobName: "Report")
        #expect(!request.needsDriver, "IPP keeps imposition control and a real dry run")
    }

    @Test("a booklet fold alone does not need the driver — IPP can do that")
    func bookletFoldStaysOnIPP() {
        #expect(!DriverJobRequest(jobName: "B", fold: .bookletFoldAndStaple).needsDriver)
    }

    @Test("each driver-only feature forces the driver route")
    func driverOnlyFeatures() {
        #expect(DriverJobRequest(jobName: "s", jobType: .secure(passcode: "1234")).needsDriver)
        #expect(DriverJobRequest(jobName: "p", jobType: .sampleSet).needsDriver)
        #expect(DriverJobRequest(jobName: "z", fold: .zFoldInside).needsDriver)
        #expect(DriverJobRequest(jobName: "c", fold: .cFoldOutside).needsDriver)
        #expect(DriverJobRequest(jobName: "q", squareFold: .normal).needsDriver)
        #expect(DriverJobRequest(jobName: "t", trimBooklet: true).needsDriver)
        #expect(DriverJobRequest(jobName: "e", separatorsAfterEachSet: true).needsDriver)
        #expect(DriverJobRequest(jobName: "i",
            imageShift: (side1: Points(6), side2: Points(6))).needsDriver)
        #expect(DriverJobRequest(jobName: "a",
            accounting: AccountingIdentity(system: "XSA", userID: "pm")).needsDriver)
    }

    @Test("covers on differing stock need the driver; matching stock does not")
    func coversRouteByStock() {
        // IPP takes only one per-page media rule, so differing covers cannot be
        // expressed there.
        #expect(DriverJobRequest(jobName: "d",
            frontCoverTray: "tray-1", backCoverTray: "tray-3").needsDriver)
        #expect(!DriverJobRequest(jobName: "s",
            frontCoverTray: "tray-3", backCoverTray: "tray-3").needsDriver)
    }
}

@Suite("Driver options match the vendor's own recipes")
struct DriverOptionBuilderTests {

    @Test("booklet fold and staple sets what the Xerox dialog sets")
    func bookletRecipe() {
        // From xrcC90xx.xml, the "Booklet Fold and Staple" item.
        let o = DriverOptionBuilder.options(
            for: DriverJobRequest(jobName: "B", fold: .bookletFoldAndStaple))
        #expect(o["XRFinishing"] == "Booklet")
        #expect(o["XRFoldOption"] == "BiFoldAndStaple")
        #expect(o["XRBookletLayout"] == "True")
        #expect(o["Duplex"] == "DuplexTumble", "the accelerator forces tumble")
        #expect(o["XROutputDestination"] == "Auto")
        #expect(o["XRBannerSheet"] == "None", "folding is incompatible with banners")
    }

    @Test("print inside and print outside are the fold direction")
    func foldDirectionEncodesInsideOutside() {
        let inside = DriverOptionBuilder.options(
            for: DriverJobRequest(jobName: "c", fold: .cFoldInside))
        let outside = DriverOptionBuilder.options(
            for: DriverJobRequest(jobName: "c", fold: .cFoldOutside))
        #expect(inside["XRFoldOption"] == "CFold")
        #expect(inside["XRFoldDirection"] == "Concave")
        #expect(outside["XRFoldDirection"] == "Convex")
        #expect(inside["XRFoldCount"] == "Single", "tri-folds are single-sheet")
    }

    @Test("Z fold half sheet carries a binding side")
    func zFoldHalfBinding() {
        let left = DriverOptionBuilder.options(
            for: DriverJobRequest(jobName: "z", fold: .zFoldHalfLeftBind))
        let right = DriverOptionBuilder.options(
            for: DriverJobRequest(jobName: "z", fold: .zFoldHalfRightBind))
        #expect(left["XRFoldOption"] == "ZFoldHalf")
        #expect(left["XRFoldSide"] == "Left")
        #expect(right["XRFoldSide"] == "Right")
        #expect(left["XRFoldDirection"] != right["XRFoldDirection"])
    }

    @Test("secure print carries the passcode and suppresses the banner")
    func securePrint() {
        let o = DriverOptionBuilder.options(for: DriverJobRequest(
            jobName: "Payroll", jobType: .secure(passcode: "4821")))
        #expect(o["XRJobType"] == "Secure")
        #expect(o["XRJobPassword"] == "4821")
        // *XRAccelerator: "*XRJobType Secure *XRBannerSheet None"
        #expect(o["XRBannerSheet"] == "None")
    }

    @Test("a delayed job carries the release time in the vendor's format")
    func delayedPrint() {
        var components = DateComponents()
        components.year = 2026; components.month = 9; components.day = 21
        components.hour = 7; components.minute = 30
        let date = Calendar(identifier: .gregorian).date(from: components)!

        let o = DriverOptionBuilder.options(for: DriverJobRequest(
            jobName: "Overnight", jobType: .delayed(at: date)))
        #expect(o["XRJobType"] == "Delay")
        #expect(o["XRJobReleaseTime"] == "2026:09:21:07:30")
    }

    @Test("differing covers become Different, matching ones Same")
    func coverOptions() {
        let differing = DriverOptionBuilder.options(for: DriverJobRequest(
            jobName: "d", frontCoverTray: "tray-1", backCoverTray: "tray-3"))
        #expect(differing["XRCoverOption"] == "Different")

        let same = DriverOptionBuilder.options(for: DriverJobRequest(
            jobName: "s", frontCoverTray: "tray-3", backCoverTray: "tray-3"))
        #expect(same["XRCoverOption"] == "Same")

        let frontOnly = DriverOptionBuilder.options(for: DriverJobRequest(
            jobName: "f", frontCoverTray: "tray-3"))
        #expect(frontOnly["XRCoverOption"] == "Front")
        #expect(frontOnly["XRPageInputSlot"] == "Tray3")
    }

    @Test("tray names are translated from IPP to the PPD's vocabulary")
    func trayTranslation() {
        // The PPD calls the bypass "Bypass"; the AltaLink PPD called it Tray5.
        #expect(DriverOptionBuilder.ppdTray("tray-1") == "Tray1")
        #expect(DriverOptionBuilder.ppdTray("tray-4") == "Tray4")
        #expect(DriverOptionBuilder.ppdTray("manual") == "Bypass")
    }

    @Test("paper sizes are translated too — Ledger is Tabloid in the PPD")
    func paperTranslation() {
        #expect(DriverOptionBuilder.ppdPageSize(.a3) == "A3")
        #expect(DriverOptionBuilder.ppdPageSize(.ledger) == "Tabloid")
        #expect(DriverOptionBuilder.ppdPageSize(.b5) == "B5")
    }

    @Test("accounting identity reaches the options")
    func accounting() {
        let o = DriverOptionBuilder.options(for: DriverJobRequest(
            jobName: "a",
            accounting: AccountingIdentity(
                system: "XSA", userID: "pouya", accountID: "ATC")))
        #expect(o["XRAccountingSystem"] == "XSA")
        #expect(o["XRAccountingUserID"] == "pouya")
        #expect(o["XRAccountingAccountID"] == "ATC")
    }

    @Test("the command line is deterministic, so it can be shown and compared")
    func argumentsAreStable() {
        let options = DriverOptionBuilder.options(
            for: DriverJobRequest(jobName: "B", fold: .bookletFoldAndStaple))
        let a = DriverOptionBuilder.arguments(
            queue: "PrimeLink_C9065", file: URL(fileURLWithPath: "/tmp/x.pdf"),
            options: options, jobName: "B")
        let b = DriverOptionBuilder.arguments(
            queue: "PrimeLink_C9065", file: URL(fileURLWithPath: "/tmp/x.pdf"),
            options: options, jobName: "B")
        #expect(a == b, "option order must not vary between runs")
        #expect(a.first == "-d")
        #expect(a.last == "/tmp/x.pdf")
    }

    @Test("tri-folds declare the paper they are restricted to")
    func triFoldPaperLimits() {
        // UG p.263: C and Z on Letter/A4; Z-half on Tabloid/A3/B4.
        #expect(DriverFold.cFoldInside.permittedPaper.contains(.a4))
        #expect(!DriverFold.cFoldInside.permittedPaper.contains(.a3))
        #expect(DriverFold.zFoldHalfLeftBind.permittedPaper.contains(.a3))
        #expect(DriverFold.cFoldInside.needsTriFoldModule)
        #expect(!DriverFold.bookletFoldAndStaple.needsTriFoldModule)
    }
}

@Suite("Reading the local CUPS configuration")
struct DriverQueueParsingTests {

    @Test("option lines are parsed into choices and the current value")
    func parsesOptionListing() {
        let text = """
        XRFoldOption/Folding: *None BiFold CFold ZFold ZFoldHalf BiFoldAndStaple
        XRFinisher/Finisher: SCT OCT BRFinisher *PRBookletMakerFinisher
        XRSquareFoldTrimmer/SquareFold Trimmer: *False True
        """
        let (options, defaults) = DriverQueueFinder.parseOptions(text)

        #expect(options["XRFoldOption"]?.contains("BiFoldAndStaple") == true)
        #expect(options["XRFoldOption"]?.contains("CFold") == true)
        #expect(defaults["XRFoldOption"] == "None")
        #expect(defaults["XRFinisher"] == "PRBookletMakerFinisher")
        #expect(defaults["XRSquareFoldTrimmer"] == "False")
    }

    @Test("a quoted model name is extracted whole")
    func parsesQuotedModel() {
        let line = "copies=1 device-uri=lpd://192.168.22.24 "
            + "printer-make-and-model='Xerox PrimeLink C9065, 5.19.3' printer-state=3"
        #expect(DriverQueueFinder.value(of: "printer-make-and-model", in: line)
            == "Xerox PrimeLink C9065, 5.19.3")
        #expect(DriverQueueFinder.value(of: "device-uri", in: line)
            == "lpd://192.168.22.24")
    }

    @Test("a queue on the wrong PPD is recognised as wrong")
    func detectsWrongBinding() {
        let wrong = DriverQueue(
            name: "PrimeLink_C9065", deviceURI: "lpd://192.168.22.24",
            modelName: "Xerox AltaLink B8045, 5.19.3", options: [:], defaults: [:])
        #expect(!wrong.isPrimeLinkC9065)
        #expect(!wrong.supportsFolding)

        let right = DriverQueue(
            name: "PrimeLink_C9065", deviceURI: "lpd://192.168.22.24",
            modelName: "Xerox PrimeLink C9065, 5.19.3",
            options: ["XRFoldOption": ["None", "BiFold", "CFold", "ZFold", "BiFoldAndStaple"],
                      "XRJobType": ["Normal", "Secure"]],
            defaults: ["XRFinisher": "PRBookletMakerFinisher"])
        #expect(right.isPrimeLinkC9065)
        #expect(right.supportsFolding)
        #expect(right.supportsTriFold)
        #expect(right.supportsSecurePrint)
        #expect(right.installedFinisher == "PRBookletMakerFinisher")
    }

    @Test("square fold is only claimed when the trimmer is declared installed")
    func squareFoldNeedsTheTrimmer() {
        let without = DriverQueue(
            name: "q", deviceURI: "", modelName: "Xerox PrimeLink C9065",
            options: ["XRSquareFoldOption": ["None", "Normal"]],
            defaults: ["XRSquareFoldTrimmer": "False"])
        #expect(!without.supportsSquareFold,
                "offering a control the hardware lacks is worse than omitting it")

        let with = DriverQueue(
            name: "q", deviceURI: "", modelName: "Xerox PrimeLink C9065",
            options: ["XRSquareFoldOption": ["None", "Normal"]],
            defaults: ["XRSquareFoldTrimmer": "True"])
        #expect(with.supportsSquareFold)
    }
}
