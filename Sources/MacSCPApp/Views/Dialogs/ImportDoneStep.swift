import MacSCPCore
import SwiftUI

/// Step 3: say what was saved.
struct ImportDoneStep: View {
    let outcome: ImportOutcome
    let unreadable: Int

    let onDone: () -> Void
    let onImportMore: () -> Void

    private var hasProblem: Bool { outcome.failed > 0 || outcome.passwordsFailed > 0 }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 16) {
                Image(systemName: hasProblem ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(hasProblem ? Color.orange : Color.green)
                    .accessibilityHidden(true)

                Text(title)
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)

                if !rows.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                            if index > 0 { Divider() }
                            summaryRow(row.label, row.value)
                        }
                    }
                    .padding(.horizontal, 14)
                    .background(MaterialTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(MaterialTheme.outlineVariant, lineWidth: 1)
                    )
                    .frame(width: 380)
                }

                if let advice {
                    Text(advice)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 440)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(MaterialTheme.surfaceBackground)

            ImportStepFooter {
                Button("Import from Another Source", action: onImportMore)
                Spacer()
                Button("Done", action: onDone)
                    .importPrimary(true)
            }
        }
        // Done is the default button, so Escape needs its own.
        .background {
            Button("Close", action: onDone)
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .accessibilityHidden(true)
        }
    }

    /// Counts beyond the one in the title; zero rows are left out.
    private var rows: [(label: String, value: Int)] {
        [
            ("Skipped, already added", outcome.skipped),
            ("Not saved", outcome.failed),
            ("Could not be read", unreadable),
            ("Passwords saved in the vault", outcome.passwordsSaved),
            ("Passwords not saved", outcome.passwordsFailed),
            ("Need an SSH key file", outcome.needKeyFile.count),
        ].filter { $0.1 > 0 }
    }

    private var title: String {
        if outcome.failed > 0 {
            return "Imported \(outcome.imported) of \(importCount(outcome.imported + outcome.failed))"
        }
        return "Imported \(importCount(outcome.imported))"
    }

    private var advice: String? {
        var lines: [String] = []
        if outcome.failed > 0 {
            lines.append("Some hosts could not be saved. \(outcome.failureReason ?? "Check the log for details.")")
        }
        if outcome.passwordsFailed > 0 {
            lines.append("Enter the missing passwords when you connect. The log has details.")
        }
        if !outcome.needKeyFile.isEmpty {
            // Name a few so the user knows which hosts to edit, without filling the sheet.
            let shown = outcome.needKeyFile.prefix(3)
            let rest = outcome.needKeyFile.count - shown.count
            let names = (shown + (rest > 0 ? ["\(rest) more"] : [])).formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
            lines.append("Edit \(names) and choose an SSH key file before connecting.")
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    private func summaryRow(_ label: String, _ value: Int) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text("\(value)")
                .monospacedDigit()
                .fontWeight(.semibold)
        }
        .font(.callout)
        .padding(.vertical, 9)
        .accessibilityElement(children: .combine)
    }
}
