import Foundation
import Units

/// Fold types the C/Z folder and booklet maker can produce.
public enum DriverFold: String, CaseIterable, Hashable, Sendable, Codable {
    case none
    case bookletFold            // bi-fold, multiple sheets
    case bookletFoldAndStaple   // saddle stitch
    case cFoldInside, cFoldOutside
    case zFoldInside, zFoldOutside
    case zFoldHalfLeftBind, zFoldHalfRightBind

    public var label: String {
        switch self {
        case .none:                  return "No folding"
        case .bookletFold:           return "Booklet fold"
        case .bookletFoldAndStaple:  return "Booklet fold and staple"
        case .cFoldInside:           return "C tri-fold, print inside"
        case .cFoldOutside:          return "C tri-fold, print outside"
        case .zFoldInside:           return "Z tri-fold, print inside"
        case .zFoldOutside:          return "Z tri-fold, print outside"
        case .zFoldHalfLeftBind:     return "Z fold half sheet, left bind"
        case .zFoldHalfRightBind:    return "Z fold half sheet, right bind"
        }
    }

    /// Tri-folds need the C/Z folder; the booklet folds need the booklet maker.
    public var needsTriFoldModule: Bool {
        switch self {
        case .cFoldInside, .cFoldOutside, .zFoldInside, .zFoldOutside,
             .zFoldHalfLeftBind, .zFoldHalfRightBind:
            return true
        default:
            return false
        }
    }

    /// The manual is strict: tri-folds take 60–90 g/m² uncoated only, C and Z on
    /// Letter/A4, Z-half on Tabloid/A3/B4 (UG p.255, p.263).
    public var permittedPaper: [PaperSize] {
        switch self {
        case .cFoldInside, .cFoldOutside, .zFoldInside, .zFoldOutside:
            return [.a4, .letter]
        case .zFoldHalfLeftBind, .zFoldHalfRightBind:
            return [.a3, .ledger, .b4]
        default:
            return []
        }
    }
}

public enum SquareFold: String, CaseIterable, Hashable, Sendable, Codable {
    case off, lessSquare2, lessSquare1, normal, moreSquare1, moreSquare2

    var ppdValue: String {
        switch self {
        case .off:          return "None"
        case .lessSquare2:  return "Low2"
        case .lessSquare1:  return "Low1"
        case .normal:       return "Normal"
        case .moreSquare1:  return "High1"
        case .moreSquare2:  return "High2"
        }
    }

    public var label: String {
        switch self {
        case .off:          return "Off"
        case .lessSquare2:  return "Least pressure"
        case .lessSquare1:  return "Less pressure"
        case .normal:       return "Normal"
        case .moreSquare1:  return "More pressure"
        case .moreSquare2:  return "Most pressure — flattest spine"
        }
    }
}

public enum DriverJobType: Hashable, Sendable {
    case normal
    /// Held until the passcode is typed at the panel. Release is panel-only.
    case secure(passcode: String)
    /// Prints one set, holds the rest.
    case sampleSet
    case delayed(at: Date)
    case store(mailbox: Int)
}

public enum DriverPunch: String, CaseIterable, Hashable, Sendable, Codable {
    case none, swedish, coil

    public var label: String {
        switch self {
        case .none: return "No driver punch"
        case .swedish: return "Swedish 4-hole"
        case .coil: return "Coil punch (GBC AdvancedPunch Pro)"
        }
    }
}

public struct AccountingIdentity: Hashable, Sendable {
    public var system: String      // XSA / XNA / LocalAccounting / ChargePrint
    public var userID: String?
    public var accountID: String?
    public var billingID: String?

    public init(system: String, userID: String? = nil,
                accountID: String? = nil, billingID: String? = nil) {
        self.system = system
        self.userID = userID
        self.accountID = accountID
        self.billingID = billingID
    }
}

/// A job for the driver route.
public struct DriverJobRequest: Hashable, Sendable {
    public var jobName: String
    public var copies: Int
    public var colour: Bool
    public var duplex: Bool
    public var paper: PaperSize?
    public var tray: String?

    public var jobType: DriverJobType
    public var fold: DriverFold
    public var squareFold: SquareFold
    public var trimBooklet: Bool
    public var bookletLayout: Bool
    public var punch: DriverPunch
    public var enhancedGloss: Bool
    public var skipBlankPages: Bool
    public var mirror: Bool
    public var bannerSheet: Bool
    public var blankCovers: Bool

    /// Front and back covers may use *different* stock on this route, unlike IPP.
    public var frontCoverTray: String?
    public var backCoverTray: String?
    public var separatorsAfterEachSet: Bool
    public var separatorTray: String?
    /// Binding-margin nudge, per side, in points.
    public var imageShift: (side1: Points, side2: Points)?
    public var accounting: AccountingIdentity?

    public init(
        jobName: String, copies: Int = 1, colour: Bool = false, duplex: Bool = true,
        paper: PaperSize? = nil, tray: String? = nil,
        jobType: DriverJobType = .normal, fold: DriverFold = .none,
        squareFold: SquareFold = .off, trimBooklet: Bool = false,
        bookletLayout: Bool = false,
        frontCoverTray: String? = nil, backCoverTray: String? = nil,
        separatorsAfterEachSet: Bool = false, separatorTray: String? = nil,
        imageShift: (side1: Points, side2: Points)? = nil,
        accounting: AccountingIdentity? = nil,
        punch: DriverPunch = .none,
        enhancedGloss: Bool = false, skipBlankPages: Bool = false,
        mirror: Bool = false, bannerSheet: Bool = false, blankCovers: Bool = false
    ) {
        self.jobName = jobName; self.copies = copies; self.colour = colour
        self.duplex = duplex; self.paper = paper; self.tray = tray
        self.jobType = jobType; self.fold = fold; self.squareFold = squareFold
        self.trimBooklet = trimBooklet; self.bookletLayout = bookletLayout
        self.frontCoverTray = frontCoverTray; self.backCoverTray = backCoverTray
        self.separatorsAfterEachSet = separatorsAfterEachSet
        self.separatorTray = separatorTray
        self.imageShift = imageShift; self.accounting = accounting
        self.punch = punch; self.enhancedGloss = enhancedGloss
        self.skipBlankPages = skipBlankPages; self.mirror = mirror
        self.bannerSheet = bannerSheet; self.blankCovers = blankCovers
    }

    public static func == (a: DriverJobRequest, b: DriverJobRequest) -> Bool {
        a.jobName == b.jobName
            && a.copies == b.copies
            && a.colour == b.colour
            && a.duplex == b.duplex
            && a.paper == b.paper
            && a.tray == b.tray
            && a.jobType == b.jobType
            && a.fold == b.fold
            && a.squareFold == b.squareFold
            && a.trimBooklet == b.trimBooklet
            && a.bookletLayout == b.bookletLayout
            && a.punch == b.punch
            && a.enhancedGloss == b.enhancedGloss
            && a.skipBlankPages == b.skipBlankPages
            && a.mirror == b.mirror
            && a.bannerSheet == b.bannerSheet
            && a.blankCovers == b.blankCovers
            && a.frontCoverTray == b.frontCoverTray
            && a.backCoverTray == b.backCoverTray
            && a.separatorsAfterEachSet == b.separatorsAfterEachSet
            && a.separatorTray == b.separatorTray
            && a.accounting == b.accounting
            && a.imageShift?.side1 == b.imageShift?.side1
            && a.imageShift?.side2 == b.imageShift?.side2
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(jobName)
        hasher.combine(copies)
        hasher.combine(colour)
        hasher.combine(duplex)
        hasher.combine(paper)
        hasher.combine(tray)
        hasher.combine(jobType)
        hasher.combine(fold)
        hasher.combine(squareFold)
        hasher.combine(trimBooklet)
        hasher.combine(bookletLayout)
        hasher.combine(punch)
        hasher.combine(enhancedGloss)
        hasher.combine(skipBlankPages)
        hasher.combine(mirror)
        hasher.combine(bannerSheet)
        hasher.combine(blankCovers)
        hasher.combine(frontCoverTray)
        hasher.combine(backCoverTray)
        hasher.combine(separatorsAfterEachSet)
        hasher.combine(separatorTray)
        hasher.combine(accounting)
        hasher.combine(imageShift?.side1)
        hasher.combine(imageShift?.side2)
    }

    /// True when this job needs the driver at all. Anything else is better sent
    /// over IPP, where we keep control of imposition and get a real dry run.
    public var needsDriver: Bool {
        if case .normal = jobType {} else { return true }
        if fold != .none && fold != .bookletFold && fold != .bookletFoldAndStaple { return true }
        if squareFold != .off || trimBooklet { return true }
        if frontCoverTray != nil && backCoverTray != nil
            && frontCoverTray != backCoverTray { return true }
        if separatorsAfterEachSet || imageShift != nil || accounting != nil { return true }
        if punch != .none || enhancedGloss || skipBlankPages || mirror || bannerSheet { return true }
        if blankCovers && (frontCoverTray != nil || backCoverTray != nil) { return true }
        if tray == "tray-6" || tray == "tray-7" { return true }
        return false
    }
}

/// Turns a request into `lp -o` options.
///
/// The mappings and the co-settings below are transcribed from the vendor's own
/// driver definition (`xrcC90xx.xml`) and the PPD's `*XRAccelerator` lines, so a
/// job we build agrees with one the Xerox dialog would have built.
public enum DriverOptionBuilder {

    public static func options(for request: DriverJobRequest) -> [String: String] {
        var o: [String: String] = [:]

        o["Collate"] = "True"
        o["Duplex"] = request.duplex ? "DuplexNoTumble" : "None"
        o["XROutputColor"] = request.colour ? "PrintAsColor" : "PrintAsGrayscale"
        o["XRColorCorrection"] = request.colour ? "Auto" : "Gray"
        if let paper = request.paper { o["PageSize"] = ppdPageSize(paper) }
        if let tray = request.tray { o["InputSlot"] = ppdTray(tray) }

        o["XRBannerSheet"] = request.bannerSheet ? "AtStart" : "None"
        switch request.punch {
        case .none: break
        case .swedish: o["XRPunchOption"] = "SwedishPunch"
        case .coil: o["XRPunchOption"] = "CoilPunch"
        }
        if request.enhancedGloss { o["XRGlossLevel"] = "Enhanced" }
        if request.skipBlankPages { o["XRSkipBlankPages"] = "True" }
        if request.mirror { o["MirrorPrint"] = "True" }

        applyJobType(request.jobType, to: &o)
        applyFold(request.fold, to: &o)

        if request.bookletLayout {
            o["XRBookletLayout"] = "True"
            // *XRAccelerator: "*XRBookletLayout True *Duplex DuplexTumble".
            // The vendor forces this, and our own test prints confirmed it.
            o["Duplex"] = "DuplexTumble"
        }

        if request.squareFold != .off {
            o["XRSquareFoldOption"] = request.squareFold.ppdValue
        }
        if request.trimBooklet { o["XRTrimBooklet"] = "True" }

        applyCovers(request, to: &o)

        if request.separatorsAfterEachSet {
            o["XRSeparatorSheetType"] = "AfterSet"
            if let tray = request.separatorTray {
                o["XRSeparatorSheetMediaSource"] = ppdTray(tray)
            }
        }

        if let shift = request.imageShift {
            o["XRImageShiftOption"] = "Independent"
            o["XRImageShiftX1"] = String(Int(shift.side1.value.rounded()))
            o["XRImageShiftX2"] = String(Int(shift.side2.value.rounded()))
        }

        if let accounting = request.accounting {
            o["XRAccountingSystem"] = accounting.system
            if let id = accounting.userID { o["XRAccountingUserID"] = id }
            if let id = accounting.accountID { o["XRAccountingAccountID"] = id }
            if let id = accounting.billingID { o["XRAccountingBillingID"] = id }
        }

        return o
    }

    private static func applyJobType(_ type: DriverJobType, to o: inout [String: String]) {
        switch type {
        case .normal:
            o["XRJobType"] = "Normal"
        case .secure(let passcode):
            o["XRJobType"] = "Secure"
            o["XRJobPassword"] = passcode
            // *XRAccelerator: "*XRJobType Secure *XRBannerSheet None"
            o["XRBannerSheet"] = "None"
        case .sampleSet:
            o["XRJobType"] = "Proof"
        case .store(let mailbox):
            o["XRJobType"] = "StoreInFolder"
            o["XRJobMailbox"] = String(max(1, min(500, mailbox)))
            o["XRStoreFileInFolderOptions"] = "Private"
        case .delayed(let date):
            o["XRJobType"] = "Delay"
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy:MM:dd:HH:mm"
            o["XRJobReleaseTime"] = formatter.string(from: date)
            o["XRBannerSheet"] = "None"
        }
    }

    /// The fold recipes, verbatim from the vendor dialog: "print inside" and
    /// "print outside" are `XRFoldDirection` Concave and Convex, and left/right
    /// binding is `XRFoldSide`.
    private static func applyFold(_ fold: DriverFold, to o: inout [String: String]) {
        guard fold != .none else { return }
        o["XRFoldEdge"] = "ShortEdge"

        switch fold {
        case .none:
            return
        case .bookletFold, .bookletFoldAndStaple:
            o["XRFinishing"] = "Booklet"
            o["XRFoldOption"] = fold == .bookletFold ? "BiFold" : "BiFoldAndStaple"
            o["XRBookletLayout"] = "True"
            o["Duplex"] = "DuplexTumble"
            o["XRFoldCount"] = "Multiple"
            o["XRFoldDirection"] = "Convex"
            // *XRAccelerator: a booklet fold forces automatic output routing.
            o["XROutputDestination"] = "Auto"
        case .cFoldInside, .cFoldOutside:
            o["XRFinishing"] = "Fold"
            o["XRFoldOption"] = "CFold"
            o["XRFoldCount"] = "Single"
            o["XRFoldDirection"] = fold == .cFoldInside ? "Concave" : "Convex"
        case .zFoldInside, .zFoldOutside:
            o["XRFinishing"] = "Fold"
            o["XRFoldOption"] = "ZFold"
            o["XRFoldCount"] = "Single"
            o["XRFoldDirection"] = fold == .zFoldInside ? "Concave" : "Convex"
        case .zFoldHalfLeftBind, .zFoldHalfRightBind:
            o["XRFinishing"] = "Fold"
            o["XRFoldOption"] = "ZFoldHalf"
            o["XRFoldCount"] = "Single"
            o["XRFoldDirection"] = fold == .zFoldHalfLeftBind ? "Convex" : "Concave"
            o["XRFoldSide"] = fold == .zFoldHalfLeftBind ? "Left" : "Right"
        }

        // Folding is incompatible with banner pages and annotations.
        o["XRBannerSheet"] = "None"
        o["XRAnnotationOption"] = "None"
    }

    private static func applyCovers(_ request: DriverJobRequest, to o: inout [String: String]) {
        switch (request.frontCoverTray, request.backCoverTray) {
        case (nil, nil):
            return
        case (.some(let front), nil):
            o["XRCoverOption"] = "Front"
            o["XRPageInputSlot"] = ppdTray(front)
        case (nil, .some(let back)):
            o["XRCoverOption"] = "Back"
            o["XRPageInputSlot"] = ppdTray(back)
        case (.some(let front), .some(let back)):
            // The one thing IPP cannot do: differing stock front and back.
            o["XRCoverOption"] = front == back ? "Same" : "Different"
            o["XRPageInputSlot"] = ppdTray(front)
        }
        o["XRFrontCoverKind"] = request.blankCovers ? "Blank" : "ImagedFront"
        o["XRBackCoverKind"] = request.blankCovers ? "Blank" : "ImagedFrontAndBack"
    }

    /// IPP tray keywords are `tray-1`; the PPD calls them `Tray1`, and the
    /// bypass `Bypass` rather than `Tray5` as the AltaLink PPD did.
    static func ppdTray(_ ippSource: String) -> String {
        switch ippSource {
        case "tray-1": return "Tray1"
        case "tray-2": return "Tray2"
        case "tray-3": return "Tray3"
        case "tray-4": return "Tray4"
        case "manual": return "Bypass"
        default:
            return ippSource.hasPrefix("tray-")
                ? "Tray" + ippSource.dropFirst(5)
                : ippSource
        }
    }

    static func ppdPageSize(_ paper: PaperSize) -> String {
        if paper.ippKeyword.hasPrefix("custom_") || paper.isEnvelope {
            let w = paper.ippSize.xDimension.millimetres.value
            let h = paper.ippSize.yDimension.millimetres.value
            return String(format: "Custom.%.2fx%.2fmm", locale: Locale(identifier: "en_US_POSIX"), w, h)
        }
        switch paper.name {
        case "A3": return "A3"
        case "A4": return "A4"
        case "A5": return "A5"
        case "JIS B4": return "B4"
        case "JIS B5": return "B5"
        case "Letter": return "Letter"
        case "Legal": return "Legal"
        case "Ledger": return "Tabloid"
        case "SRA3": return "SRA3"
        default: return paper.name
        }
    }

    /// The command-line form, for display and for the runner.
    public static func arguments(
        queue: String, file: URL, options: [String: String], jobName: String
    ) -> [String] {
        var args = ["-d", queue, "-t", jobName]
        for key in options.keys.sorted() {
            args.append("-o")
            args.append("\(key)=\(options[key]!)")
        }
        args.append(file.path)
        return args
    }
}
