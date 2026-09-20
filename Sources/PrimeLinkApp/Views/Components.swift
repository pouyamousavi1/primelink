import SwiftUI
import Capabilities
import JobBuilder
import PDFInspect

// Small, context-agnostic pieces. Each takes only the values it needs rather
// than the whole model, so a change elsewhere does not invalidate it.

struct Card<Content: View>: View {
    var title: String?
    @ViewBuilder let content: Content

    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 9).fill(.quaternary.opacity(0.4)))
    }
}

struct Fact: View {
    let label: String
    let value: String

    init(_ label: String, _ value: String) {
        self.label = label
        self.value = value
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: 10)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 13, weight: .medium))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
    }
}

struct NoteRow: View {
    let symbol: String
    let tint: Color
    let message: String
    let remedy: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 10))
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(message).font(.system(size: 11))
                if let remedy {
                    Text(remedy).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Renders a rule-engine finding. Findings are Identifiable, so callers can
/// ForEach them directly with stable identity.
struct FindingRow: View {
    let finding: Finding

    var body: some View {
        NoteRow(
            symbol: finding.severity == .warning
                ? "exclamationmark.triangle.fill" : "info.circle",
            tint: finding.severity == .warning ? .orange : .secondary,
            message: finding.message,
            remedy: finding.remedy)
    }
}

struct RefusalCard: View {
    let refusal: BookletRefusal

    var body: some View {
        Card {
            Label("This cannot be printed", systemImage: "exclamationmark.octagon.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.red)
                .accessibilityAddTraits(.isHeader)
            ForEach(refusal.blocking) { finding in
                VStack(alignment: .leading, spacing: 4) {
                    Text(finding.message).font(.system(size: 12))
                    if let remedy = finding.remedy {
                        Text(remedy).font(.system(size: 12, weight: .medium))
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

struct DocumentCard: View {
    let document: SourceDocument
    let onChooseAnother: () -> Void

    var body: some View {
        Card {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "doc.text")
                    .font(.system(size: 22))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(document.url.lastPathComponent)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("\(document.pageCount) pages · \(document.paper?.name ?? "unrecognised size")")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Choose another", action: onChooseAnother)
                    .buttonStyle(.link)
                    .font(.system(size: 11))
            }

            if !document.issues.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    // DocumentIssue is Hashable, so it identifies itself —
                    // no index-based identity, which would break on reorder.
                    ForEach(document.issues, id: \.self) { issue in
                        NoteRow(
                            symbol: issue.isBlocking
                                ? "exclamationmark.octagon.fill" : "info.circle",
                            tint: issue.isBlocking ? .red : .secondary,
                            message: issue.message,
                            remedy: issue.remedy)
                    }
                }
                .padding(.top, 8)
            }
        }
    }
}

struct EmptyDropTarget: View {
    let symbol: String
    let title: String
    let subtitle: String
    let isTargeted: Bool

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 44, weight: .thin))
                .foregroundStyle(isTargeted ? Color.accentColor : .secondary)
                .accessibilityHidden(true)
            Text(title).font(.system(size: 17, weight: .medium))
            Text(subtitle)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(isTargeted ? Color.accentColor.opacity(0.07) : .clear)
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(
                    isTargeted ? Color.accentColor : Color.secondary.opacity(0.3),
                    style: StrokeStyle(lineWidth: 1.5, dash: [7, 5]))
                .padding(24)
        }
        .animation(.easeOut(duration: 0.12), value: isTargeted)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title). \(subtitle)")
    }
}

struct TrayChip: View {
    let tray: Tray

    private var canFold: Bool { tray.feed.canFold }

    var body: some View {
        VStack(spacing: 1) {
            Text(tray.describesPaper).font(.system(size: 11, weight: .medium))
            HStack(spacing: 3) {
                // Feed direction decides whether this tray can fold at all, so
                // it is shown rather than buried in a tooltip.
                Image(systemName: canFold ? "arrow.up.and.down" : "arrow.left.and.right")
                    .font(.system(size: 8))
                Text(tray.source.replacingOccurrences(of: "tray-", with: "Tray "))
                    .font(.system(size: 9))
            }
            .foregroundStyle(canFold ? Color.green : Color.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(canFold
            ? "\(tray.source), \(tray.describesPaper), short edge first, can fold booklets"
            : "\(tray.source), \(tray.describesPaper), long edge first, cannot fold")
        .help(canFold
            ? "\(tray.describesPaper), short-edge first — can fold booklets"
            : "\(tray.describesPaper), long-edge first — cannot fold")
    }
}

/// A card that folds away, showing a one-line summary of what is inside.
///
/// The print panel grew to four cards of controls, most of which most jobs never
/// touch. Collapsing them keeps the common path — drop a file, press print —
/// two decisions long, while leaving everything reachable. The summary matters:
/// a collapsed section that hides an active setting would be worse than no
/// collapsing at all.
struct CollapsibleCard<Content: View>: View {
    let title: String
    let summary: String
    /// Draws attention when the section holds a non-default setting.
    var isActive: Bool = false
    @Binding var isExpanded: Bool
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.18)) { isExpanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    Text(title).font(.system(size: 12, weight: .semibold))
                    if isActive {
                        Circle().fill(Color.accentColor).frame(width: 5, height: 5)
                    }
                    Spacer()
                    Text(summary)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(title). \(summary).")
            .accessibilityHint(isExpanded ? "Collapse" : "Expand")

            if isExpanded {
                content
                    .padding(.top, 12)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 9).fill(.quaternary.opacity(0.4)))
    }
}


extension String {
    /// Sentence case for a summary assembled from lower-case fragments.
    var capitalizedFirst: String {
        isEmpty ? self : prefix(1).uppercased() + dropFirst()
    }
}
