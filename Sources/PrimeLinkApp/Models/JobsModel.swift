import Foundation
import Observation
import IPPCore
import IPPClient
import PrinterSession

@MainActor
@Observable
final class JobsModel {
    private(set) var active: [JobRecord] = []
    private(set) var recent: [JobRecord] = []
    private(set) var error: String?
    private(set) var isPaused = false
    var isBusy = false

    private var client: IPPClient

    init(client: IPPClient) { self.client = client }

    func reconnect(client: IPPClient) { self.client = client }

    func refresh() async {
        do {
            active = try await client.getJobs(
                which: "not-completed",
                requested: ["job-id", "job-name", "job-state", "job-state-reasons",
                            "job-originating-user-name", "job-media-sheets", "job-k-octets"]
            ).jobRecords
            recent = try await client.getJobs(
                which: "completed",
                requested: ["job-id", "job-name", "job-state", "job-state-reasons",
                            "job-originating-user-name", "job-media-sheets"]
            ).jobRecords.suffix(12).reversed()
            error = nil
        } catch {
            self.error = "\(error)"
        }
    }

    func hold(_ job: JobRecord) async { await act { try await self.client.holdJob(jobID: job.id) } }
    func release(_ job: JobRecord) async { await act { try await self.client.releaseJob(jobID: job.id) } }
    func cancel(_ job: JobRecord) async { await act { try await self.client.cancelJob(jobID: job.id) } }

    func pausePrinter() async {
        await act { try await self.client.pausePrinter() }
        isPaused = true
    }
    func resumePrinter() async {
        await act { try await self.client.resumePrinter() }
        isPaused = false
    }

    /// Clears the whole queue. Irreversible, so the interface confirms first.
    func purgeAll() async { await act { try await self.client.purgeJobs() } }

    private func act(_ operation: @escaping () async throws -> IPPMessage) async {
        isBusy = true
        defer { isBusy = false }
        do {
            let reply = try await operation()
            if !reply.status.isSuccess { error = "The printer refused: \(reply.status)" }
            else { error = nil }
        } catch {
            self.error = "\(error)"
        }
        await refresh()
    }
}
