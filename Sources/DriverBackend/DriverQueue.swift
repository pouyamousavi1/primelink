import Foundation

/// A CUPS queue backed by the Xerox driver.
///
/// Some of this printer's features cannot be reached over IPP at all: the PPD's
/// options emit no PostScript, and the vendor's own filter chain serialises them
/// into XCPT, a proprietary Xerox print ticket. Covers on differing stock,
/// secure print, tri-folds, tabs, separators, image shift and accounting are
/// only reachable by routing a job through that chain — which means a correctly
/// bound CUPS queue.
public struct DriverQueue: Hashable, Sendable {
    public var name: String
    public var deviceURI: String
    /// The `*ModelName` of the PPD the queue is actually bound to.
    public var modelName: String
    /// Choices the bound PPD offers, keyed by option name.
    public var options: [String: [String]]
    /// Currently selected value per option.
    public var defaults: [String: String]

    /// Whether this queue is bound to a PrimeLink C9065 PPD rather than, say,
    /// the AltaLink B8045 PPD this machine was mis-bound to for who knows how
    /// long. Driving the wrong PPD would silently discard most of what we send.
    public var isPrimeLinkC9065: Bool {
        modelName.localizedCaseInsensitiveContains("PrimeLink C9065")
    }

    public func choices(_ option: String) -> [String] { options[option] ?? [] }
    public func supports(_ option: String, _ value: String) -> Bool {
        choices(option).contains(value)
    }

    /// Folding is the clearest signal that the binding is right: the AltaLink
    /// PPD names its folds differently and offers no tri-folds.
    public var supportsFolding: Bool {
        supports("XRFoldOption", "BiFoldAndStaple")
    }
    public var supportsTriFold: Bool {
        supports("XRFoldOption", "CFold") && supports("XRFoldOption", "ZFold")
    }
    /// Only meaningful when the SquareFold Trimmer is declared installed.
    public var supportsSquareFold: Bool {
        defaults["XRSquareFoldTrimmer"] == "True" && options["XRSquareFoldOption"] != nil
    }
    public var supportsSecurePrint: Bool { supports("XRJobType", "Secure") }
    public var supportsAccounting: Bool { options["XRAccountingSystem"] != nil }
    public var installedFinisher: String? { defaults["XRFinisher"] }
}

public enum DriverQueueError: Error, CustomStringConvertible {
    case noQueueFound
    case wrongModel(queue: String, boundTo: String)
    case toolFailed(String, Int32, String)

    public var description: String {
        switch self {
        case .noQueueFound:
            return "No print queue on this Mac is set up for the PrimeLink C9065."
        case .wrongModel(let queue, let model):
            return "The queue '\(queue)' is bound to a \(model) driver, not a PrimeLink C9065. "
                 + "Jobs sent through it would have most of their settings discarded."
        case .toolFailed(let tool, let status, let output):
            return "\(tool) exited \(status): \(output)"
        }
    }
}

/// Reads the local CUPS configuration. Read-only: it runs `lpstat` and
/// `lpoptions`, never `lpadmin`.
public struct DriverQueueFinder: Sendable {
    public init() {}

    public func discover() throws -> [DriverQueue] {
        let listing = try run("/usr/bin/lpstat", ["-v"])
        var queues: [DriverQueue] = []

        for line in listing.split(separator: "\n") {
            // "device for NAME: uri"
            guard line.hasPrefix("device for "),
                  let colon = line.firstIndex(of: ":") else { continue }
            let name = String(line[line.index(line.startIndex, offsetBy: 11) ..< colon])
                .trimmingCharacters(in: .whitespaces)
            let uri = String(line[line.index(after: colon)...])
                .trimmingCharacters(in: .whitespaces)

            let detail = (try? run("/usr/bin/lpoptions", ["-p", name])) ?? ""
            let model = Self.value(of: "printer-make-and-model", in: detail) ?? "unknown"

            let optionText = (try? run("/usr/bin/lpoptions", ["-p", name, "-l"])) ?? ""
            let (options, defaults) = Self.parseOptions(optionText)

            queues.append(DriverQueue(
                name: name, deviceURI: uri, modelName: model,
                options: options, defaults: defaults))
        }
        return queues
    }

    /// The queue to use, or a refusal that says why. Prefers a correctly-bound
    /// queue pointing at the given host.
    public func queue(forHost host: String) throws -> DriverQueue {
        let all = try discover()
        let correct = all.filter(\.isPrimeLinkC9065)
        guard !correct.isEmpty else {
            if let candidate = all.first(where: { $0.deviceURI.contains(host) }) {
                throw DriverQueueError.wrongModel(
                    queue: candidate.name, boundTo: candidate.modelName)
            }
            throw DriverQueueError.noQueueFound
        }
        // Prefer one that actually points at this printer.
        return correct.first { $0.deviceURI.contains(host) } ?? correct[0]
    }

    // MARK: - Parsing

    /// `lpoptions -p NAME -l` prints one option per line:
    /// `XRFoldOption/Folding: *None BiFold CFold`
    static func parseOptions(_ text: String) -> ([String: [String]], [String: String]) {
        var options: [String: [String]] = [:]
        var defaults: [String: String] = [:]

        for line in text.split(separator: "\n") {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = String(line[line.startIndex ..< colon])
            let name = key.split(separator: "/").first.map(String.init) ?? key
            let values = line[line.index(after: colon)...]
                .split(separator: " ")
                .map(String.init)
                .filter { !$0.isEmpty }

            options[name] = values.map { $0.hasPrefix("*") ? String($0.dropFirst()) : $0 }
            if let selected = values.first(where: { $0.hasPrefix("*") }) {
                defaults[name] = String(selected.dropFirst())
            }
        }
        return (options, defaults)
    }

    /// `lpoptions -p NAME` prints space-separated key=value pairs, with values
    /// optionally quoted.
    static func value(of key: String, in text: String) -> String? {
        guard let range = text.range(of: "\(key)=") else { return nil }
        var rest = text[range.upperBound...]
        if rest.first == "'" {
            rest = rest.dropFirst()
            guard let end = rest.firstIndex(of: "'") else { return nil }
            return String(rest[rest.startIndex ..< end])
        }
        let end = rest.firstIndex(of: " ") ?? rest.endIndex
        return String(rest[rest.startIndex ..< end])
    }

    @discardableResult
    func run(_ tool: String, _ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let output = String(data: data, encoding: .utf8) ?? ""
        guard process.terminationStatus == 0 else {
            throw DriverQueueError.toolFailed(tool, process.terminationStatus, output)
        }
        return output
    }
}
