import Foundation
import IPPCore

public enum IPPClientError: Error, CustomStringConvertible {
    case httpStatus(Int, body: Data)
    case emptyResponse
    case requestIDMismatch(sent: UInt32, received: UInt32)
    case localNetworkLikelyDenied(underlying: Error)
    case transport(Error)
    /// The reply arrived but could not be parsed. The bytes are kept, because a
    /// codec failure against a real device is only diagnosable with them.
    case undecodableResponse(underlying: Error, savedTo: URL?)

    public var description: String {
        switch self {
        case .httpStatus(let code, let body):
            return "printer returned HTTP \(code) (\(body.count) bytes)"
        case .emptyResponse:
            return "printer returned an empty body"
        case .requestIDMismatch(let s, let r):
            return "response request-id \(r) does not match request \(s)"
        case .localNetworkLikelyDenied(let e):
            // Two quite different causes produce the same timeout, and naming
            // only one of them sends people to the wrong place — as it did when
            // this Mac had simply moved to another subnet.
            return """
                the printer did not respond. Either it is not on this network — \
                check the address, and that this Mac is on the same one — or \
                macOS is blocking local-network access, which is under \
                System Settings > Privacy & Security > Local Network. \
                Underlying: \(e.localizedDescription)
                """
        case .transport(let e):
            return "transport failure: \(e.localizedDescription)"
        case .undecodableResponse(let e, let url):
            let where_ = url.map { " Raw reply saved to \($0.path)." } ?? ""
            return "the printer replied with something unparseable: \(e).\(where_)"
        }
    }
}

/// Where an IPP printer lives, and how to address it.
public struct IPPEndpoint: Hashable, Sendable {
    public var host: String
    public var port: Int
    public var resource: String

    public init(host: String, port: Int = 631, resource: String = "/ipp/print") {
        self.host = host
        self.port = port
        self.resource = resource
    }

    /// The HTTP URL the request is POSTed to.
    ///
    /// Plain `http` deliberately: port 443 on this device accepts TCP and
    /// advertises TLS 1.2, but will not complete a handshake with the system
    /// TLS stack, so `ipps` is not a usable route here.
    public var httpURL: URL {
        var c = URLComponents()
        c.scheme = "http"
        c.host = host
        c.port = port
        c.path = resource
        return c.url!
    }

    /// The value for the mandatory `printer-uri` operation attribute.
    public var printerURI: String {
        port == 631 ? "ipp://\(host)\(resource)" : "ipp://\(host):\(port)\(resource)"
    }
}

/// Moves IPP messages over a transport. Abstracted so tests can drive the
/// client from recorded bytes with no network.
public protocol IPPTransport: Sendable {
    func send(_ body: Data, to url: URL) async throws -> (status: Int, body: Data)
}

public struct URLSessionIPPTransport: IPPTransport {
    private let session: URLSession

    public init(timeout: TimeInterval = 30) {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout * 2
        // Some IPP stacks mishandle pipelined or chunked requests; the device
        // also advertises compression-supported = none, so everything is sent
        // as one known-length body.
        config.httpShouldUsePipelining = false
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        self.session = URLSession(configuration: config)
    }

    public func send(_ body: Data, to url: URL) async throws -> (status: Int, body: Data) {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/ipp", forHTTPHeaderField: "Content-Type")
        request.setValue("application/ipp", forHTTPHeaderField: "Accept")
        request.setValue(String(body.count), forHTTPHeaderField: "Content-Length")
        // URLSession adds "Accept-Encoding: gzip, deflate, br" unless told
        // otherwise, and this printer answers that with HTTP 406 Not
        // Acceptable — consistent with its compression-supported = none.
        // Measured: identical request bytes get 200 without the header and 406
        // with it. Overriding to identity is not an optimisation, it is the
        // difference between working and not.
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        request.httpBody = body

        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        return (status, data)
    }
}

/// A minimal IPP client covering the operations this printer supports.
public struct IPPClient: Sendable {
    public let endpoint: IPPEndpoint
    private let transport: IPPTransport
    private let requestIDs: RequestIDGenerator

    public init(endpoint: IPPEndpoint, transport: IPPTransport = URLSessionIPPTransport()) {
        self.endpoint = endpoint
        self.transport = transport
        self.requestIDs = RequestIDGenerator()
    }

    actor RequestIDGenerator {
        private var next: UInt32 = 1
        func take() -> UInt32 {
            defer { next = next == UInt32.max ? 1 : next + 1 }
            return next
        }
    }

    // MARK: - Message construction

    /// Builds a request with the operation attributes IPP requires, in the
    /// order it requires them: charset and natural-language must come first.
    public func request(
        _ operation: IPPOperation,
        requestID: UInt32,
        operationAttributes extra: [IPPAttribute] = [],
        jobAttributes: [IPPAttribute] = [],
        document: Data = Data()
    ) -> IPPMessage {
        var op: [IPPAttribute] = [
            IPPAttribute(name: "attributes-charset", value: .charset("utf-8")),
            IPPAttribute(name: "attributes-natural-language", value: .naturalLanguage("en")),
            IPPAttribute(name: "printer-uri", value: .uri(endpoint.printerURI)),
        ]
        op.append(contentsOf: extra)

        var groups = [IPPAttributeGroup(tag: .operationAttributes, attributes: op)]
        if !jobAttributes.isEmpty {
            groups.append(IPPAttributeGroup(tag: .jobAttributes, attributes: jobAttributes))
        }

        return IPPMessage(
            code: operation.rawValue,
            requestID: requestID,
            groups: groups,
            trailingData: document
        )
    }

    // MARK: - Execution

    /// Sends a message and returns both the decoded reply and the raw bytes,
    /// so callers can archive a response as a test fixture.
    public func executeRaw(_ message: IPPMessage) async throws -> (message: IPPMessage, raw: Data) {
        let body = try IPPEncoder.encode(message)
        let result: (status: Int, body: Data)
        do {
            result = try await transport.send(body, to: endpoint.httpURL)
        } catch {
            let ns = error as NSError
            if ns.domain == NSURLErrorDomain,
               ns.code == NSURLErrorTimedOut
                   || ns.code == NSURLErrorCannotConnectToHost
                   || ns.code == NSURLErrorNetworkConnectionLost
                   || ns.code == NSURLErrorNotConnectedToInternet {
                throw IPPClientError.localNetworkLikelyDenied(underlying: error)
            }
            throw IPPClientError.transport(error)
        }

        guard result.status == 200 else {
            throw IPPClientError.httpStatus(result.status, body: result.body)
        }
        guard !result.body.isEmpty else { throw IPPClientError.emptyResponse }

        let decoded: IPPMessage
        do {
            decoded = try IPPDecoder.decode(result.body)
        } catch {
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("ipp-undecodable-\(UUID().uuidString.prefix(8)).bin")
            try? result.body.write(to: url)
            throw IPPClientError.undecodableResponse(underlying: error, savedTo: url)
        }
        guard decoded.requestID == message.requestID else {
            throw IPPClientError.requestIDMismatch(sent: message.requestID, received: decoded.requestID)
        }
        return (decoded, result.body)
    }

    @discardableResult
    public func execute(_ message: IPPMessage) async throws -> IPPMessage {
        try await executeRaw(message).message
    }

    // MARK: - Operations

    /// `requested` defaults to everything, plus the two attributes this device
    /// only returns when asked by name.
    public func getPrinterAttributes(
        requested: [String] = ["all", "media-col-database", "printer-description"]
    ) async throws -> (message: IPPMessage, raw: Data) {
        let id = await requestIDs.take()
        let attrs = [IPPAttribute(
            name: "requested-attributes",
            values: requested.map { .keyword($0) }
        )]
        return try await executeRaw(request(.getPrinterAttributes, requestID: id, operationAttributes: attrs))
    }

    /// The no-paper dry run. Asks the printer whether it would accept a job
    /// built from exactly these attributes.
    public func validateJob(
        jobName: String,
        documentFormat: String = "application/pdf",
        jobAttributes: [IPPAttribute]
    ) async throws -> IPPMessage {
        let id = await requestIDs.take()
        let op = [
            IPPAttribute(name: "job-name", value: .name(jobName)),
            IPPAttribute(name: "document-format", value: .mimeMediaType(documentFormat)),
        ]
        return try await execute(request(
            .validateJob, requestID: id,
            operationAttributes: op, jobAttributes: jobAttributes
        ))
    }

    public func printJob(
        jobName: String,
        documentFormat: String = "application/pdf",
        jobAttributes: [IPPAttribute],
        document: Data
    ) async throws -> IPPMessage {
        let id = await requestIDs.take()
        let op = [
            IPPAttribute(name: "job-name", value: .name(jobName)),
            IPPAttribute(name: "document-format", value: .mimeMediaType(documentFormat)),
        ]
        return try await execute(request(
            .printJob, requestID: id,
            operationAttributes: op, jobAttributes: jobAttributes, document: document
        ))
    }

    public func getJobAttributes(jobID: Int, requested: [String] = ["all"]) async throws -> IPPMessage {
        let id = await requestIDs.take()
        let op = [
            IPPAttribute(name: "job-id", value: .integer(jobID)),
            IPPAttribute(name: "requested-attributes", values: requested.map { .keyword($0) }),
        ]
        return try await execute(request(.getJobAttributes, requestID: id, operationAttributes: op))
    }

    public func getJobs(
        which: String = "not-completed",
        requested: [String] = ["job-id", "job-name", "job-state", "job-state-reasons", "job-media-sheets"]
    ) async throws -> IPPMessage {
        let id = await requestIDs.take()
        let op = [
            IPPAttribute(name: "which-jobs", value: .keyword(which)),
            IPPAttribute(name: "requested-attributes", values: requested.map { .keyword($0) }),
        ]
        return try await execute(request(.getJobs, requestID: id, operationAttributes: op))
    }

    public func cancelJob(jobID: Int) async throws -> IPPMessage {
        let id = await requestIDs.take()
        let op = [IPPAttribute(name: "job-id", value: .integer(jobID))]
        return try await execute(request(.cancelJob, requestID: id, operationAttributes: op))
    }

    /// Holds a queued job so it does not print until released.
    public func holdJob(jobID: Int) async throws -> IPPMessage {
        let id = await requestIDs.take()
        let op = [IPPAttribute(name: "job-id", value: .integer(jobID))]
        return try await execute(request(.holdJob, requestID: id, operationAttributes: op))
    }

    public func releaseJob(jobID: Int) async throws -> IPPMessage {
        let id = await requestIDs.take()
        let op = [IPPAttribute(name: "job-id", value: .integer(jobID))]
        return try await execute(request(.releaseJob, requestID: id, operationAttributes: op))
    }

    /// Stops the printer accepting further work from the queue. Jobs already
    /// queued stay queued.
    public func pausePrinter() async throws -> IPPMessage {
        let id = await requestIDs.take()
        return try await execute(request(.pausePrinter, requestID: id))
    }

    public func resumePrinter() async throws -> IPPMessage {
        let id = await requestIDs.take()
        return try await execute(request(.resumePrinter, requestID: id))
    }

    /// Removes every job from the queue. Destructive and irreversible, so
    /// callers must confirm with the user first.
    public func purgeJobs() async throws -> IPPMessage {
        let id = await requestIDs.take()
        return try await execute(request(.purgeJobs, requestID: id))
    }

    /// Makes the device flash or beep, so the user can confirm which machine
    /// this app is actually aimed at.
    public func identifyPrinter(action: String = "flash") async throws -> IPPMessage {
        let id = await requestIDs.take()
        let op = [IPPAttribute(name: "identify-actions", value: .keyword(action))]
        return try await execute(request(.identifyPrinter, requestID: id, operationAttributes: op))
    }
}
