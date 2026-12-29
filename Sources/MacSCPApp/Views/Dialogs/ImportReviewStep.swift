import MacSCPCore
import SwiftUI

/// Step 2: check the hosts, set options, import.
struct ImportReviewStep: View {
    let items: [ImportedSession]
    /// Where the hosts came from, for the title.
    let sourceName: String
    let plan: ImportPlan
    let notes: [String]
    let failureMessage: String?

    @Binding var selectedIDs: Set<UUID>
    @Binding var skipDuplicates: Bool
    @Binding var includeSecrets: Bool
    @Binding var groupOverride: String

    let onBack: () -> Void
    let onImport: () -> Void
    let onClose: () -> Void

    private var isMixedSources: Bool { Set(items.map(\.source)).count > 1 }
    private var isMixedProtocols: Bool { Set(items.map(\.profile.protocolType)).count > 1 }
    private var hasSecrets: Bool { items.contains { $0.secret?.isEmpty == false } }
    private var alreadyAddedCount: Int { plan.alreadyAddedIDs.count }
    private var isAllAdded: Bool { skipDuplicates && alreadyAddedCount == items.count }

    var body: some View {
        VStack(spacing: 0) {
            ImportStepHeader(
                title: "Review \(importCount(items.count)) from \(sourceName)",
                subtitle: "Nothing is saved until you import."
            ) {
                Button(action: onBack) {
                    Label("Back", systemImage: "chevron.left")
                }
                .controlSize(.large)
                .keyboardShortcut("[", modifiers: .command)
            }

            VStack(alignment: .leading, spacing: 8) {
                if let failureMessage {
                    ImportNotice(kind: .problem, message: failureMessage)
                }
                if isAllAdded {
                    ImportNotice(
                        kind: .info,
                        message: items.count == 1
                            ? "This host is already added. There is nothing new to import."
                            : "All \(items.count) hosts are already added. There is nothing new to import."
                    )
                }
                ForEach(notes, id: \.self) { note in
                    ImportNotice(kind: .info, message: note)
                }

                HStack(spacing: 12) {
                    Text(selectionSummary)
                        .font(.callout)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Select All") {
                        selectedIDs = Set(items.map(\.id))
                    }
                    Button("Select None") {
                        selectedIDs = []
                    }
                }
                .buttonStyle(.borderless)
                .disabled(isAllAdded)

                List(items) { item in
                    row(item)
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(MaterialTheme.outlineVariant, lineWidth: 1)
                )

                options
                    .padding(.top, 4)
            }
            .padding(16)
            .background(MaterialTheme.surfaceBackground)

            ImportStepFooter {
                if plan.replacing > 0 {
                    Text("\(importCount(plan.replacing, "saved host")) will be replaced.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(isAllAdded ? "Close" : "Cancel", action: onClose)
                    .keyboardShortcut(.cancelAction)
                    .opacity(isAllAdded ? 0 : 1)
                    .accessibilityHidden(isAllAdded)
                if isAllAdded {
                    Button("Done", action: onClose)
                        .importPrimary(true)
                } else {
                    Button(plan.sessions.isEmpty ? "Import Hosts" : "Import \(importCount(plan.sessions.count))", action: onImport)
                        .importPrimary(true)
                        .monospacedDigit()
                        .disabled(plan.sessions.isEmpty)
                }
            }
        }
    }

    private var selectionSummary: String {
        var text = "\(plan.sessions.count) of \(items.count) selected"
        if alreadyAddedCount > 0 {
            text += " · \(alreadyAddedCount) already added"
        }
        return text
    }

    private var options: some View {
        HStack(spacing: 16) {
            if alreadyAddedCount > 0 {
                Toggle("Skip already added", isOn: $skipDuplicates)
            }
            if hasSecrets {
                Toggle("Save passwords in the encrypted vault", isOn: $includeSecrets)
            }
            Spacer()
            Text("Group")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Keep original", text: $groupOverride)
                .textFieldStyle(.roundedBorder)
                .frame(width: 160)
                .accessibilityLabel("Group override")
        }
        .toggleStyle(.checkbox)
        .font(.callout)
    }

    private func row(_ item: ImportedSession) -> some View {
        let isAdded = plan.alreadyAddedIDs.contains(item.id)
        let isLocked = isAdded && skipDuplicates
        let profile = item.profile
        let userPart = profile.username.isEmpty ? "" : "\(profile.username)@"

        // Tags sit outside the checkbox so a locked row does not fade out its own explanation.
        return HStack(spacing: 6) {
            Toggle(isOn: Binding(
                get: { !isLocked && selectedIDs.contains(item.id) },
                set: { checked in
                    if checked {
                        selectedIDs.insert(item.id)
                    } else {
                        selectedIDs.remove(item.id)
                    }
                }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.displayTitle)
                        .font(.body.weight(.medium))
                        .lineLimit(1)
                    Text("\(userPart)\(profile.host):\(String(profile.port))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .padding(.leading, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .toggleStyle(.checkbox)
            .disabled(isLocked)

            if item.secret?.isEmpty == false {
                Image(systemName: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help("Includes password")
                    .accessibilityLabel("Includes password")
            }
            if isMixedProtocols {
                tag(profile.protocolType.displayName)
            }
            if isMixedSources {
                tag(item.source.displayName)
            }
            if !profile.group.isEmpty,
               profile.group.caseInsensitiveCompare(item.source.displayName) != .orderedSame {
                tag(profile.group)
            }
            if item.needsKeyFile {
                tag("Needs key file")
            }
            if isAdded {
                tag("Already added")
            }
        }
        .padding(.vertical, 2)
    }

    private func tag(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(MaterialTheme.surfaceContainerHigh, in: Capsule())
            .foregroundStyle(.secondary)
    }
}
