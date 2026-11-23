/// The owner's declaration supplies installables that IPP does not report.
public enum FittedHardware {
    /// What the owner has fitted (Xerox brochure PC9BR-01U, full configuration).
    public static let installables: [String: String] = [
        "XRHCF": "OHCF2",
        "XRFinisher": "PRBookletMakerFinisher",
        "XRFoldUnit": "True",
        "XRHolePunch": "TwoandFour",
        "XRGBCAdvancedPunch": "SpartaPunchISO",
        "XRSquareFoldTrimmer": "True",
        "XRLanFax": "True",
    ]

    public struct Mismatch: Hashable, Sendable {
        public let option: String
        public let have: String?
        public let want: String
    }

    /// Only compare declarations the bound PPD can actually accept.
    public static func mismatches(on queue: DriverQueue) -> [Mismatch] {
        installables.keys.sorted().compactMap { option in
            let want = installables[option]!
            guard queue.supports(option, want), queue.defaults[option] != want else { return nil }
            return Mismatch(option: option, have: queue.defaults[option], want: want)
        }
    }
}
