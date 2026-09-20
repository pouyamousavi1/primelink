import Foundation
import IPPCore
import IPPClient
import Units

let args = Args(CommandLine.arguments)
let host = args.string("host", default: "192.168.22.24")
let endpoint = IPPEndpoint(host: host)
let client = IPPClient(endpoint: endpoint)

func usage() -> Never {
    Term.out("""
    bookletctl — Booklet's test harness and diagnostic tool

    USAGE
      bookletctl <command> [--host 192.168.22.24] [options]

    COMMANDS
      get-attrs      Fetch and print printer attributes.
                     --filter <substr>  only matching attribute names
                     --raw-out <path>   also save the raw IPP response bytes
      inspect <pdf>  Report what a PDF actually contains before printing it
      print <pdf>    Make a booklet from a PDF
                     --finished <size>  finished page size (default A4, or 'match')
                     --copies <n>       number of booklets
                     --colour           colour instead of black and white
                     --tray <name>      force a tray (normally chosen for you)
                     --rtl              right-to-left binding
                     --max-sheets <n>   sheets per booklet (default 15)
                     --dry-run          impose and show, but do not send
                     --validate-only    submit for validation only
                     --out <dir>        where to write the imposed PDFs
      scan-caps      What the scanner can do
      scan           Scan to a PDF on this Mac
                     --source feeder|platen   (default feeder)
                     --duplex                 both sides in one pass
                     --colour colour|grey|mono
                     --dpi 200|300|400|600
                     --size A4|A3|Letter      constrain the scan area
                     --jpeg                   JPEG instead of PDF
                     --out <name>             output file stem
      nup <pdf>      Lay several pages on each sheet (--per-sheet 2|4|6|9|16)
      driver         What the CUPS/Xerox-driver route offers
      status         Human summary: state, trays with feed direction, supplies
      trays          Which tray holds what, and whether it can fold
      validate       Run the Validate-Job probe matrix (no paper consumed)
      calibrate      Milestone 0: generate test pages, impose, optionally print
                     --pages <n>        source pages (default 4)
                     --out <dir>        where to write the PDFs
                     --max-sides <n>    truncate to n sheet sides (1 = front only)
                     --submit           actually send it
                     --validate-only    submit for validation but do not print
                     --one-sided        simplex, finishings=none: geometry probe
                     --flip-back        rotate back sides 180 (if duplex inverted)
                     --clockwise        rotate sheets the other way
                     --safe-area        shrink ~0.972 to clear the 4.1mm border
                     --creep            force creep compensation on
                     --gutter <pt>      spine gutter in points
      identify       Flash the panel so you can confirm the target machine
      jobs           List jobs currently on the device
      help           This text
    """)
    exit(0)
}

// MARK: - Commands

func cmdGetAttrs() async throws {
    let (message, raw) = try await client.getPrinterAttributes()
    if let path = args.string("raw-out") {
        try raw.write(to: URL(fileURLWithPath: path))
        Term.err("wrote \(raw.count) raw bytes to \(path)")
    }
    guard let attrs = message.printerAttributes else {
        Term.fail("no printer-attributes group in response")
    }
    let filter = args.string("filter")?.lowercased()
    var shown = 0
    for a in attrs.attributes.sorted(by: { $0.name < $1.name }) {
        if let f = filter, !a.name.lowercased().contains(f) { continue }
        Term.out(a.line)
        shown += 1
    }
    Term.err("\nstatus \(message.status) · \(shown) of \(attrs.attributes.count) attributes shown · \(raw.count) bytes")
}

func cmdStatus() async throws {
    let (message, _) = try await client.getPrinterAttributes()
    guard let a = message.printerAttributes else { Term.fail("no printer attributes") }

    Term.heading("Printer")
    Term.out("model         \(a["printer-make-and-model"]?.asString ?? "?")")
    Term.out("firmware      \(a["printer-firmware-string-version"]?.asString ?? "?")")
    Term.out("state         \(stateName(a["printer-state"]?.asInt))")
    Term.out("reasons       \(a["printer-state-reasons"]?.asStrings.joined(separator: ", ") ?? "none")")
    Term.out("accepting     \(a["printer-is-accepting-jobs"]?.asBool.map(String.init) ?? "?")")
    Term.out("queued jobs   \(a["queued-job-count"]?.asInt.map(String.init) ?? "?")")

    if let alerts = a["printer-alert-description"]?.asStrings, !alerts.isEmpty {
        Term.heading("Alerts (device's own wording)")
        for alert in alerts { Term.out("• \(alert)") }
    }

    Term.heading("Supplies")
    let names = a["marker-names"]?.asStrings ?? []
    let levels = a["marker-levels"]?.asInts ?? []
    let types = a["marker-types"]?.asStrings ?? []
    for (i, name) in names.enumerated() {
        let level = i < levels.count ? levels[i] : -1
        let type = i < types.count ? types[i] : ""
        let short = name.split(separator: ";").first.map(String.init) ?? name
        let bar = level >= 0 ? String(repeating: "#", count: max(0, level / 5)) : ""
        let flag = level == 0 ? "  <-- EMPTY" : (isLow(level) ? "  <-- low" : "")
        Term.out(short.pad(30) + "\(level)%".padLeft(5) + "  " + type.pad(7) + bar + flag)
    }
    try await printTrays(a)
}

func isLow(_ v: Int) -> Bool { v > 0 && v <= 15 }

func printTrays(_ a: IPPAttributeGroup) async throws {
    Term.heading("Trays")
    Term.out("A booklet fold requires paper fed SHORT-EDGE-FIRST. A tray that")
    Term.out("feeds long-edge-first cannot produce a folded booklet, whatever")
    Term.out("size it holds.\n")

    struct Ready { var source: String; var x: Int; var y: Int; var type: String; var feed: String }
    var ready: [Ready] = []
    for entry in a["media-col-ready"]?.asCollections ?? [] {
        let size = entry.first { $0.name == "media-size" }?.first?.collectionValue
        let props = entry.first { $0.name == "media-source-properties" }?.first?.collectionValue
        ready.append(Ready(
            source: entry.first { $0.name == "media-source" }?.asString ?? "?",
            x: size?.first { $0.name == "x-dimension" }?.asInt ?? 0,
            y: size?.first { $0.name == "y-dimension" }?.asInt ?? 0,
            type: entry.first { $0.name == "media-type" }?.asString ?? "?",
            feed: props?.first { $0.name == "media-source-feed-direction" }?.asString ?? "unknown"
        ))
    }

    Term.out("TRAY".pad(10) + "SIZE".pad(12) + "FEED".pad(20) + "TYPE".pad(14) + "BOOKLET?")
    for r in ready.sorted(by: { $0.source < $1.source }) {
        let size = IPPMediaSize(x: r.x, y: r.y)
        let named = PaperSize.classify(size.pointSize)?.name
            ?? "\(r.x / 100)x\(r.y / 100)mm"
        let sef = r.feed == "short-edge-first"
        let verdict = sef ? "yes — can fold" : "NO — long-edge feed"
        Term.out(r.source.pad(10) + named.pad(12) + r.feed.pad(20) + r.type.pad(14) + verdict)
    }

    // printer-input-tray covers trays media-col-ready omits, e.g. one whose
    // media-type the firmware reports as "Other".
    let raw = a["printer-input-tray"]?.values.compactMap { v -> String? in
        if case .octets(let d) = v.content { return String(data: d, encoding: .utf8) }
        return v.stringValue
    } ?? []
    if !raw.isEmpty {
        Term.out("\nRaw printer-input-tray (includes trays absent from media-col-ready):")
        for line in raw {
            let fields = line.split(separator: ";").map(String.init)
            let name = fields.first { $0.hasPrefix("name=") }?.replacingOccurrences(of: "name=", with: "") ?? "?"
            let feed = fields.first { $0.hasPrefix("mediafeed=") }?.replacingOccurrences(of: "mediafeed=", with: "") ?? "?"
            let xfeed = fields.first { $0.hasPrefix("mediaxfeed=") }?.replacingOccurrences(of: "mediaxfeed=", with: "") ?? "?"
            let level = fields.first { $0.hasPrefix("level=") }?.replacingOccurrences(of: "level=", with: "") ?? "?"
            let maxcap = fields.first { $0.hasPrefix("maxcapacity=") }?.replacingOccurrences(of: "maxcapacity=", with: "") ?? "?"
            Term.out("  \(name): feed=\(feed)um xfeed=\(xfeed)um level=\(level)/\(maxcap)")
        }
        Term.out("\nNote: IPP reports tray levels only as a percentage here, not a")
        Term.out("sheet count, so a precise pre-flight needs SNMP.")
    }
}

func cmdTrays() async throws {
    let (message, _) = try await client.getPrinterAttributes()
    guard let a = message.printerAttributes else { Term.fail("no printer attributes") }
    try await printTrays(a)

    Term.heading("Booklet feasibility")
    for source in [PaperSize.a4, PaperSize.a5] {
        guard let sheet = source.doubledForBooklet else { continue }
        let sef = (a["media-col-ready"]?.asCollections ?? []).contains { entry in
            let size = entry.first { $0.name == "media-size" }?.first?.collectionValue
            let props = entry.first { $0.name == "media-source-properties" }?.first?.collectionValue
            let x = size?.first { $0.name == "x-dimension" }?.asInt
            let y = size?.first { $0.name == "y-dimension" }?.asInt
            let feed = props?.first { $0.name == "media-source-feed-direction" }?.asString
            return x == sheet.ippSize.xDimension.value
                && y == sheet.ippSize.yDimension.value
                && feed == "short-edge-first"
        }
        let verdict = sef
            ? "POSSIBLE"
            : "NOT POSSIBLE — needs \(sheet.name) loaded short-edge-first"
        Term.out("\(source.name) booklet on \(sheet.name) sheets: \(verdict)")
    }
}

func cmdIdentify() async throws {
    let reply = try await client.identifyPrinter(action: args.string("action", default: "flash"))
    Term.out("identify-printer: \(reply.status)")
}

func cmdJobs() async throws {
    let reply = try await client.getJobs(which: args.string("which", default: "not-completed"))
    let groups = reply.groups.filter { $0.tag == .jobAttributes }
    if groups.isEmpty { Term.out("no jobs"); return }
    for g in groups {
        let id = g["job-id"]?.asInt.map(String.init) ?? "?"
        let name = g["job-name"]?.asString ?? "?"
        let state = jobStateName(g["job-state"]?.asInt)
        let reasons = g["job-state-reasons"]?.asStrings.joined(separator: ",") ?? ""
        let sheets = g["job-media-sheets"]?.asInt.map(String.init) ?? "-"
        Term.out("#\(id)  \(state)  sheets=\(sheets)  \(name)  \(reasons)")
    }
}

func stateName(_ v: Int?) -> String {
    switch v {
    case 3: return "idle (3)"
    case 4: return "processing (4)"
    case 5: return "stopped (5)"
    default: return "unknown (\(v.map(String.init) ?? "nil"))"
    }
}

func jobStateName(_ v: Int?) -> String {
    switch v {
    case 3: return "pending"
    case 4: return "pending-held"
    case 5: return "processing"
    case 6: return "processing-stopped"
    case 7: return "canceled"
    case 8: return "aborted"
    case 9: return "completed"
    default: return "state-\(v.map(String.init) ?? "?")"
    }
}

// MARK: - Entry

do {
    switch args.command {
    case "get-attrs":        try await cmdGetAttrs()
    case "status":           try await cmdStatus()
    case "trays":            try await cmdTrays()
    case "identify":         try await cmdIdentify()
    case "jobs":             try await cmdJobs()
    case "validate":         try await cmdValidateMatrix(client: client)
    case "calibrate":        try await cmdCalibrate(client: client, args: args)
    case "inspect":          try cmdInspect(args: args)
    case "ink":              try cmdInkCoverage(args: args)
    case "nup":              try await cmdNUp(args: args)
    case "driver":           try cmdDriver(host: host, args: args)
    case "print":            try await cmdPrint(client: client, args: args)
    case "scan-caps":        try await cmdScanCaps(host: host)
    case "scan":             try await cmdScan(host: host, args: args)
    case "help", "--help", "-h": usage()
    default:
        Term.err("unknown command '\(args.command)'")
        usage()
    }
} catch {
    Term.fail("\(error)")
}
