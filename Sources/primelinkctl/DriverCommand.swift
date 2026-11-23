import Foundation
import DriverBackend
import Units

/// Reports what the local CUPS queues offer, and what a driver-route job would
/// actually send. Read-only.
func cmdDriver(host: String, args: Args) throws {
    let finder = DriverQueueFinder()

    Term.heading("Print queues on this Mac")
    let queues = try finder.discover()
    for queue in queues {
        let mark = queue.isPrimeLinkC9065 ? "OK " : "   "
        Term.out("\(mark)\(queue.name.pad(34))\(queue.modelName)")
        Term.out("   \(queue.deviceURI)")
    }

    Term.heading("Route for this printer")
    do {
        let queue = try finder.queue(forHost: host)
        Term.out("queue         \(queue.name)")
        Term.out("model         \(queue.modelName)")
        Term.out("finisher      \(queue.installedFinisher ?? "not declared")")
        Term.out("folding       \(queue.supportsFolding ? "yes" : "no")")
        Term.out("tri-fold      \(queue.supportsTriFold ? "yes" : "no")")
        Term.out("square fold   \(queue.supportsSquareFold ? "yes" : "no — trimmer not declared installed")")
        Term.out("coil punch    \(queue.supportsCoilPunch ? "yes" : "no — GBC punch not declared installed")")
        Term.out("secure print  \(queue.supportsSecurePrint ? "yes" : "no")")
        Term.out("accounting    \(queue.supportsAccounting ? "yes" : "no")")

        if let folds = queue.options["XRFoldOption"] {
            Term.out("fold options  \(folds.joined(separator: ", "))")
        }

        // Show what a representative driver-only job would send.
        Term.heading("Example: a secure Z-folded job")
        let request = DriverJobRequest(
            jobName: "Example", copies: 1, paper: .a4, tray: "tray-3",
            jobType: .secure(passcode: "4821"), fold: .zFoldInside)
        let options = DriverOptionBuilder.options(for: request)
        Term.out("needs the driver route: \(request.needsDriver)")
        for key in options.keys.sorted() {
            let supported = queue.options[key].map { $0.contains(options[key]!) }
            let mark = supported == false ? "  <-- not offered by this queue" : ""
            Term.out("  -o \(key)=\(options[key]!)\(mark)")
        }
    } catch {
        Term.out("\(error)")
        return
    }

    guard let path = args.string("submit") else { return }

    // A secure job is held at the machine until someone types the passcode at
    // the panel, so this exercises the whole Xerox filter path without
    // consuming a sheet.
    let queue = try finder.queue(forHost: host)
    let passcode = args.string("passcode", default: "4821")
    let request = DriverJobRequest(
        jobName: "PrimeLink driver route check",
        copies: 1, colour: false, duplex: false,
        paper: .a4, tray: args.string("tray"),
        jobType: .secure(passcode: passcode))
    let options = DriverOptionBuilder.options(for: request)

    let runner = DriverJobRunner()
    let unsupported = runner.unsupportedOptions(options, on: queue)
    Term.heading("Submitting a held secure job")
    if unsupported.isEmpty {
        Term.out("every option is offered by this queue")
    } else {
        Term.out("NOT offered by this queue: \(unsupported.joined(separator: ", "))")
    }

    let submission = try runner.submit(
        file: URL(fileURLWithPath: path), to: queue,
        options: options, jobName: request.jobName)
    Term.out("\n\(submission.command)")
    Term.out("\n-> \(submission.output)")
    Term.out("job id: \(submission.jobID.map(String.init) ?? "unknown")")
    Term.out("passcode: \(passcode)  (release it at the panel, or it stays held)")

    if args.has("cancel-after"), let id = submission.jobID {
        Thread.sleep(forTimeInterval: 3)
        try runner.cancel(jobID: id, on: queue)
        Term.out("\ncancelled job \(id) — nothing printed")
    }
}
