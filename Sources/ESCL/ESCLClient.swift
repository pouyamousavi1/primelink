import Foundation
import Units

public enum ESCLError: Error, CustomStringConvertible {
    case httpStatus(Int, path: String)
    case noJobLocation
    case malformedCapabilities(String)
    case scannerBusy(String)
    case cancelled

    public var description: String {
        switch self {
        case .httpStatus(let code, let path):
            return "scanner returned HTTP \(code) for \(path)"
        case .noJobLocation:
            return "the scanner accepted the job but did not say where to collect it"
        case .malformedCapabilities(let detail):
            return "could not read the scanner's capabilities: \(detail)"
        case .scannerBusy(let state):
            return "the scanner is \(state)"
        case .cancelled:
            return "the scan was cancelled"
        }
    }
}

/// Accepts the printer's self-signed certificate, and only the printer's.
///
/// eSCL on this device redirects plain HTTP to HTTPS, and the certificate is
/// self-signed, so the default trust evaluation refuses it. Rather than
/// disabling validation globally, this accepts the server trust for exactly the
/// configured host and defers everything else to the system.
final class PrinterTrustDelegate: NSObject, URLSessionDelegate, @unchecked Sendable {
    private let host: String
    init(host: String) { self.host = host }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge
    ) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              challenge.protectionSpace.host == host,
              let trust = challenge.protectionSpace.serverTrust
        else {
            return (.performDefaultHandling, nil)
        }
        return (.useCredential, URLCredential(trust: trust))
    }
}

/// A scanned page or document, as the scanner produced it.
public struct ScannedDocument: Sendable {
    public var data: Data
    public var format: String
    public var index: Int

    public init(data: Data, format: String, index: Int) {
        self.data = data
        self.format = format
        self.index = index
    }
}

public actor ESCLClient {
    public let host: String
    private let session: URLSession
    private let base: URL

    public init(host: String, timeout: TimeInterval = 180) {
        self.host = host
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout * 4
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        self.session = URLSession(
            configuration: config,
            delegate: PrinterTrustDelegate(host: host),
            delegateQueue: nil)
        self.base = URL(string: "https://\(host)/eSCL")!
    }

    // MARK: - Capabilities and status

    public func capabilities() async throws -> ScannerCapabilities {
        let url = base.appendingPathComponent("ScannerCapabilities")
        let (data, response) = try await session.data(from: url)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw ESCLError.httpStatus(code, path: "ScannerCapabilities") }
        return try CapabilitiesParser.parse(data)
    }

    /// The scanner's own state string, e.g. "Idle" or "Processing".
    public func status() async throws -> String {
        let url = base.appendingPathComponent("ScannerStatus")
        let (data, response) = try await session.data(from: url)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw ESCLError.httpStatus(code, path: "ScannerStatus") }
        let xml = String(data: data, encoding: .utf8) ?? ""
        if let range = xml.range(of: "<pwg:State>"),
           let end = xml.range(of: "</pwg:State>") {
            return String(xml[range.upperBound ..< end.lowerBound])
        }
        return "Unknown"
    }

    // MARK: - Scanning

    /// Runs a scan and returns every document the scanner produces.
    ///
    /// A feeder scan yields one document per sheet (or per side when duplexing),
    /// so the job is drained until the scanner reports it has nothing more —
    /// which it signals with a 404 rather than an empty body.
    public func scan(
        _ settings: ScanSettings,
        version: String = "2.63",
        onPage: (@Sendable (Int) -> Void)? = nil
    ) async throws -> [ScannedDocument] {
        let jobURL = try await createJob(settings, version: version)
        var documents: [ScannedDocument] = []

        while true {
            if Task.isCancelled {
                try? await cancel(jobURL)
                throw ESCLError.cancelled
            }
            let next = jobURL.appendingPathComponent("NextDocument")
            let (data, response) = try await session.data(from: next)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0

            if code == 404 || (code == 200 && data.isEmpty) {
                break   // the scanner has no more pages
            }
            guard code == 200 else {
                throw ESCLError.httpStatus(code, path: "NextDocument")
            }
            documents.append(ScannedDocument(
                data: data, format: settings.format, index: documents.count))
            onPage?(documents.count)
        }

        if documents.isEmpty {
            throw ESCLError.scannerBusy(
                "unable to produce a page — check that paper is loaded in the feeder")
        }
        return documents
    }

    private func createJob(_ settings: ScanSettings, version: String) async throws -> URL {
        var request = URLRequest(url: base.appendingPathComponent("ScanJobs"))
        request.httpMethod = "POST"
        request.setValue("text/xml", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(settings.xml(version: version).utf8)

        let (body, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ESCLError.httpStatus(0, path: "ScanJobs")
        }
        guard http.statusCode == 201 else {
            let detail = String(data: body, encoding: .utf8) ?? ""
            if http.statusCode == 409 {
                throw ESCLError.scannerBusy("busy with another job")
            }
            throw ESCLError.httpStatus(http.statusCode, path: "ScanJobs — \(detail.prefix(120))")
        }
        guard let location = http.value(forHTTPHeaderField: "Location"),
              let url = URL(string: location) ?? URL(string: "https://\(host)\(location)")
        else {
            throw ESCLError.noJobLocation
        }
        return url
    }

    public func cancel(_ jobURL: URL) async throws {
        var request = URLRequest(url: jobURL)
        request.httpMethod = "DELETE"
        _ = try? await session.data(for: request)
    }
}
