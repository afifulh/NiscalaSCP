import SwiftUI

/// "1 host", "58 hosts".
func importCount(_ count: Int, _ noun: String = "host") -> String {
    "\(count) \(noun)\(count == 1 ? "" : "s")"
}

/// Title bar shared by the three import steps.
struct ImportStepHeader<Leading: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var leading: Leading

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                leading
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(16)
            .background(MaterialTheme.surfaceCard)
            Divider()
        }
    }
}

/// Bottom bar shared by the three import steps.
struct ImportStepFooter<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 10) {
                content
            }
            .controlSize(.large)
            .padding(14)
            .background(MaterialTheme.surfaceCard)
        }
    }
}

/// A short message inside a step: neutral information or a problem.
struct ImportNotice: View {
    enum Kind { case info, problem }

    let kind: Kind
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: kind == .info ? "info.circle" : "exclamationmark.triangle.fill")
                .foregroundStyle(kind == .info ? Color.secondary : Color.orange)
                .accessibilityLabel(kind == .info ? "Note" : "Error")
            Text(message)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Spacer(minLength: 0)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .controlSize(.small)
            }
        }
        .padding(10)
        .background(
            kind == .info ? MaterialTheme.surfaceContainerHigh : Color.orange.opacity(0.12),
            in: RoundedRectangle(cornerRadius: 8)
        )
    }
}

extension View {
    /// Makes a button the step's single primary action, triggered by Return.
    @ViewBuilder
    func importPrimary(_ isPrimary: Bool) -> some View {
        if isPrimary {
            buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
        } else {
            buttonStyle(.bordered)
        }
    }
}
