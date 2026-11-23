import Testing
import Foundation
import Units
@testable import DriverBackend

@Suite("Bypass media through the driver")
struct BypassDriverTests {
    @Test("custom dimensions and envelope sizes use parameterised CUPS PageSize")
    func customOptions() {
        for (paper, size) in [(PaperSize.c5, "Custom.162.00x229.00mm"),
                              (.number10, "Custom.104.80x241.30mm"),
                              (.custom(widthMM: 330, heightMM: 660), "Custom.330.00x660.00mm")] {
            let options = DriverOptionBuilder.options(for: .init(jobName: "Test", paper: paper, tray: "manual"))
            #expect(options["PageSize"] == size)
            #expect(options["InputSlot"] == "Bypass")
        }
    }

    @Test("custom sizes require Custom support when the queue lists paper choices")
    func customValidation() {
        var queue = DriverQueue(name: "offline", deviceURI: "file:///dev/null", modelName: "PrimeLink C9065",
                                options: ["PageSize": ["A4", "Custom"]], defaults: [:])
        let options = ["PageSize": "Custom.330.00x660.00mm"]
        #expect(DriverJobRunner().unsupportedOptions(options, on: queue).isEmpty)
        queue.options["PageSize"] = ["A4"]
        #expect(!DriverJobRunner().unsupportedOptions(options, on: queue).isEmpty)
    }
}
