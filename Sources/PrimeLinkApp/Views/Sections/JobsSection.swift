import SwiftUI
import PrinterSession

struct JobsSection: View {
    @Environment(AppModel.self) private var model
    @State private var confirmPurge = false

    var body: some View {
        VStack(spacing: 0) {
            if model.jobs.active.isEmpty && model.jobs.recent.isEmpty {
                ContentUnavailableView(
                    "Nothing in the queue",
                    systemImage: "tray",
                    description: Text("Jobs you send will appear here while they print."))
            } else {
                List {
                    if !model.jobs.active.isEmpty {
                        SwiftUI.Section("In the queue") {
                            ForEach(model.jobs.active) { job in
                                JobRow(job: job,
                                       onHold: { Task { await model.jobs.hold(job) } },
                                       onRelease: { Task { await model.jobs.release(job) } },
                                       onCancel: { Task { await model.jobs.cancel(job) } })
                            }
                        }
                    }
                    if !model.jobs.recent.isEmpty {
                        SwiftUI.Section("Recently finished") {
                            ForEach(model.jobs.recent) { job in
                                JobRow(job: job, onHold: nil, onRelease: nil, onCancel: nil)
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }
            Divider()
            queueControls
        }
        .task { await model.jobs.refresh() }
    }

    private var queueControls: some View {
        HStack(spacing: 12) {
            if let error = model.jobs.error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11)).foregroundStyle(.orange)
            }
            Spacer()
            Button(model.jobs.isPaused ? "Resume printer" : "Pause printer") {
                Task {
                    if model.jobs.isPaused { await model.jobs.resumePrinter() }
                    else { await model.jobs.pausePrinter() }
                }
            }
            .help("Stops the printer taking new work. Queued jobs stay queued.")

            Button("Clear queue", role: .destructive) { confirmPurge = true }
                .disabled(model.jobs.active.isEmpty)

            Button {
                Task { await model.jobs.refresh() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .accessibilityLabel("Refresh queue")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .confirmationDialog(
            "Remove every job from the queue?",
            isPresented: $confirmPurge,
            titleVisibility: .visible
        ) {
            Button("Clear queue", role: .destructive) {
                Task { await model.jobs.purgeAll() }
            }
            Button("Keep them", role: .cancel) {}
        } message: {
            Text("This cannot be undone, and it affects everyone's jobs on this printer, not just yours.")
        }
    }
}

private struct JobRow: View {
    let job: JobRecord
    let onHold: (() -> Void)?
    let onRelease: (() -> Void)?
    let onCancel: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 12))
                .foregroundStyle(tint)
                .frame(width: 16)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text(job.name).font(.system(size: 12)).lineLimit(1)
                Text(detail).font(.system(size: 10)).foregroundStyle(.secondary)
            }

            Spacer()

            if job.state == .pendingHeld, let onRelease {
                Button("Release", action: onRelease).font(.system(size: 11))
            } else if job.isActive, let onHold {
                Button("Hold", action: onHold).font(.system(size: 11))
            }
            if job.isActive, let onCancel {
                Button("Cancel", role: .destructive, action: onCancel).font(.system(size: 11))
            }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(job.name), \(job.state.label)")
    }

    private var detail: String {
        var parts = ["#\(job.id)", job.state.label]
        if let owner = job.owner { parts.append(owner) }
        if let sheets = job.sheets { parts.append("\(sheets) sheet\(sheets == 1 ? "" : "s")") }
        if !job.stateReasons.isEmpty && job.stateReasons != ["none"] {
            parts.append(job.stateReasons.joined(separator: ", "))
        }
        return parts.joined(separator: " · ")
    }

    private var symbol: String {
        switch job.state {
        case .processing:        return "printer.fill"
        case .pendingHeld:       return "pause.circle.fill"
        case .pending:           return "clock"
        case .processingStopped: return "exclamationmark.triangle.fill"
        case .completed:         return "checkmark.circle.fill"
        case .canceled:          return "xmark.circle"
        case .aborted:           return "exclamationmark.octagon.fill"
        case .unknown:           return "questionmark.circle"
        }
    }

    private var tint: Color {
        switch job.state {
        case .processing:        return .blue
        case .completed:         return .green
        case .aborted, .processingStopped: return .orange
        default:                 return .secondary
        }
    }
}
