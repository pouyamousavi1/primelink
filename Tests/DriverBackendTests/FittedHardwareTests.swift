import Testing
@testable import DriverBackend

@Suite("Fitted hardware and queue updates")
struct FittedHardwareTests {
    private func queue(defaults: [String: String], options: [String: [String]]? = nil) -> DriverQueue {
        DriverQueue(
            name: "PrimeLink_C9065", deviceURI: "", modelName: "Xerox PrimeLink C9065",
            options: options ?? FittedHardware.installables.mapValues { ["False", $0] },
            defaults: defaults)
    }

    @Test("the owner's configuration finds six undeclared modules")
    func undeclaredHardware() {
        var defaults = FittedHardware.installables.mapValues { _ in "False" }
        defaults["XRFinisher"] = "PRBookletMakerFinisher"
        let mismatches = FittedHardware.mismatches(on: queue(defaults: defaults))
        #expect(mismatches.count == 6)
        #expect(mismatches.map(\.option) == mismatches.map(\.option).sorted())
        #expect(mismatches.allSatisfy { $0.have == "False" })
        #expect(mismatches.allSatisfy { $0.want == FittedHardware.installables[$0.option] })
        #expect(FittedHardware.mismatches(on: queue(defaults: FittedHardware.installables)).isEmpty)
    }

    @Test("missing options and unsupported wanted values are skipped")
    func unsupportedHardware() {
        let mismatches = FittedHardware.mismatches(on: queue(
            defaults: [:], options: ["XRHCF": ["False"], "XRFoldUnit": ["False", "True"]]))
        #expect(mismatches.count == 1)
        #expect(mismatches.first?.option == "XRFoldUnit")
        #expect(mismatches.first?.have == nil)
    }

    @Test("lpadmin command is deterministic and uses the absolute system tool")
    func command() throws {
        let command = try DriverQueueFinder.lpadminCommand(
            queue: "PrimeLink_C9065", values: ["XRFoldUnit": "True", "XRHCF": "OHCF2"])
        #expect(command == "/usr/sbin/lpadmin -p PrimeLink_C9065 -o XRFoldUnit=True -o XRHCF=OHCF2")
    }

    @Test("unsafe queue names never reach the privileged shell", arguments: [
        "PrimeLink; rm", "PrimeLink\"", "PrimeLink'", "", "queue\n", "queue-name", "quéue",
    ])
    func unsafeQueue(name: String) {
        #expect(throws: DriverQueueError.self) {
            try DriverQueueFinder.lpadminCommand(queue: name, values: ["XRHCF": "OHCF2"])
        }
    }

    @Test("option keys and values are validated too", arguments: ["", "a b", "x;rm", "\"", "$(id)", "True\n"])
    func unsafeOption(token: String) {
        #expect(throws: DriverQueueError.self) {
            try DriverQueueFinder.lpadminCommand(queue: "q", values: [token: "True"])
        }
        #expect(throws: DriverQueueError.self) {
            try DriverQueueFinder.lpadminCommand(queue: "q", values: ["XRFoldUnit": token])
        }
    }

    @Test("oversized feeder trays follow the installed module", arguments: ["OHCF2", "OHCF", "False"])
    func extraTrays(feeder: String) {
        let q = queue(defaults: ["XRHCF": feeder], options: ["InputSlot": ["Tray6", "Tray7"]])
        let expected = feeder == "OHCF2" ? ["tray-6", "tray-7"] : feeder == "OHCF" ? ["tray-6"] : []
        #expect(q.extraTrays == expected)
    }

    @Test("extra trays must also be offered by the PPD")
    func extraTraysNeedChoices() {
        #expect(queue(defaults: ["XRHCF": "OHCF2"], options: ["InputSlot": ["Tray7"]]).extraTrays == ["tray-7"])
        #expect(queue(defaults: [:], options: ["InputSlot": ["Tray6", "Tray7"]]).extraTrays.isEmpty)
    }

    @Test("coil punch requires a declared GBC module and the matching choice")
    func coilPunch() {
        let options = ["XRPunchOption": ["None", "CoilPunch"]]
        #expect(queue(defaults: ["XRGBCAdvancedPunch": "SpartaPunchISO"], options: options).supportsCoilPunch)
        #expect(!queue(defaults: ["XRGBCAdvancedPunch": "False"], options: options).supportsCoilPunch)
        #expect(!queue(defaults: [:], options: options).supportsCoilPunch)
        #expect(!queue(defaults: ["XRGBCAdvancedPunch": "SpartaPunchISO"], options: [:]).supportsCoilPunch)
    }
}
