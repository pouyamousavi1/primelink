import Foundation
import IPPCore

/// A job as the printer currently sees it.
public struct JobRecord: Hashable, Sendable, Identifiable {
    public var id: Int
    public var name: String
    public var state: JobState
    public var stateReasons: [String]
    public var owner: String?
    public var sheets: Int?
    public var sizeKOctets: Int?

    public init(from group: IPPAttributeGroup) {
        self.id = group["job-id"]?.asInt ?? -1
        self.name = group["job-name"]?.asString ?? "Untitled"
        self.state = JobState(rawValue: group["job-state"]?.asInt ?? 0) ?? .unknown
        self.stateReasons = group["job-state-reasons"]?.asStrings ?? []
        self.owner = group["job-originating-user-name"]?.asString
        self.sheets = group["job-media-sheets"]?.asInt
            ?? group["job-media-sheets-completed"]?.asInt
        self.sizeKOctets = group["job-k-octets"]?.asInt
    }

    /// Whether this job can still be acted on.
    public var isActive: Bool { state.isActive }
}

public enum JobState: Int, Hashable, Sendable {
    case pending = 3, pendingHeld = 4, processing = 5, processingStopped = 6
    case canceled = 7, aborted = 8, completed = 9, unknown = 0

    public var label: String {
        switch self {
        case .pending:           return "Waiting"
        case .pendingHeld:       return "Held"
        case .processing:        return "Printing"
        case .processingStopped: return "Stopped"
        case .canceled:          return "Cancelled"
        case .aborted:           return "Failed"
        case .completed:         return "Done"
        case .unknown:           return "Unknown"
        }
    }

    public var isActive: Bool {
        switch self {
        case .pending, .pendingHeld, .processing, .processingStopped: return true
        default: return false
        }
    }

    public var isTerminal: Bool { !isActive && self != .unknown }
}

extension IPPMessage {
    /// Every job group in a Get-Jobs reply.
    public var jobRecords: [JobRecord] {
        groups.filter { $0.tag == .jobAttributes }
            .map(JobRecord.init(from:))
            .filter { $0.id >= 0 }
    }
}
