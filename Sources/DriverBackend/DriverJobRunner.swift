import Foundation

public struct DriverSubmission: Hashable, Sendable {
    /// The CUPS job id, e.g. 42 from "PrimeLink_C9065-42".
    public var jobID: Int?
    public var queue: String
    /// Exactly what was run, so it can be shown, logged or compared against the
    /// vendor dialog's output for the same settings.
    public var command: String
    public var output: String
}

/// Submits through the Xerox filter chain via `lp`.
///
/// Deliberately thin: the value is in `DriverOptionBuilder` getting the option
/// vocabulary right. This just runs it and reports what came back.
public struct DriverJobRunner: Sendable {
    public init() {}

    /// Checks a job against the queue before sending, so an option the queue
    /// does not offer is caught here rather than silently dropped by CUPS.
    public func unsupportedOptions(
        _ options: [String: String], on queue: DriverQueue
    ) -> [String] {
        options.compactMap { key, value in
            guard let choices = queue.options[key], !choices.isEmpty else { return nil }
            // CUPS parameterises custom PageSize when the queue advertises Custom.
            if key == "PageSize", value.hasPrefix("Custom."), choices.contains("Custom") { return nil }
            // Free-text options (passcodes, IDs, times) have no choice list to check.
            return choices.contains(value) ? nil : "\(key)=\(value)"
        }.sorted()
    }

    @discardableResult
    public func submit(
        file: URL,
        to queue: DriverQueue,
        options: [String: String],
        jobName: String
    ) throws -> DriverSubmission {
        let arguments = DriverOptionBuilder.arguments(
            queue: queue.name, file: file, options: options, jobName: jobName)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/lp")
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let output = (String(data: data, encoding: .utf8) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let command = "lp " + arguments
            .map { $0.contains(" ") ? "'\($0)'" : $0 }
            .joined(separator: " ")

        guard process.terminationStatus == 0 else {
            throw DriverQueueError.toolFailed("lp", process.terminationStatus, output)
        }

        // "request id is PrimeLink_C9065-42 (1 file(s))"
        let jobID = output
            .split(separator: " ")
            .first { $0.contains("\(queue.name)-") }
            .flatMap { $0.split(separator: "-").last }
            .flatMap { Int($0) }

        return DriverSubmission(
            jobID: jobID, queue: queue.name, command: command, output: output)
    }

    /// Cancels a job submitted through this route.
    public func cancel(jobID: Int, on queue: DriverQueue) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/cancel")
        process.arguments = ["\(queue.name)-\(jobID)"]
        try process.run()
        process.waitUntilExit()
    }
}
