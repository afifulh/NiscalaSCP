import AppKit
import MacSCPCore
import SwiftUI
import UniformTypeIdentifiers

/// Import in three steps: choose a source, review the hosts, see the result.
struct ImportSessionsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let appState: AppState

    private enum Step: Equatable {
        case source
        case review
        case done(ImportOutcome)
    }

    @State private var step: Step = .source
    @State private var scannedTools: [ScannedToolEntry] = []
    @State private var isScanning = false
    @State private var busyMessage: String?
    @State private var sourceFailure: ImportSourceStep.Failure?
    @State private var reviewFailure: String?

    @State private var parsedSessions: [ImportedSession] = []
    @State private var selectedIDs: Set<UUID> = []
    @State private var sourceName = ""
    @State private var unreadable = 0

    @State private var includeSecrets = true
    @State private var skipDuplicates = true
    @State private var groupOverride = ""
    @State private var confirmTermiusImport = false

    private var plan: ImportPlan {
        ImportPlan(
            items: parsedSessions,
            selectedIDs: selectedIDs,
            existing: appState.profiles,
            skipDuplicates: skipDuplicates
        )
    }

    var body: some View {
        Group {
            switch step {
            case .source:
                sourceStep
            case .review:
                reviewStep
            case .done(let outcome):
                ImportDoneStep(
                    outcome: outcome,
                    unreadable: unreadable,
                    onDone: { dismiss() },
                    onImportMore: startOver
                )
            }
        }
        .transition(.opacity)
        .frame(width: 800, height: 630)
        .onAppear {
            runScan()
        }
        .alert("Import from Termius?", isPresented: $confirmTermiusImport) {
            Button("Continue") { runTermiusLocalImport() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("macOS will ask to let NiscalaSCP use the Termius key in your Keychain. This key unlocks the hosts and passwords Termius saved on this Mac. NiscalaSCP reads them once, and you choose what to import.\n\nChoose Allow, not Always Allow.")
        }
    }

    private var sourceStep: some View {
        ImportSourceStep(
            tools: scannedTools,
            isScanning: isScanning,
            busyMessage: busyMessage,
            failure: sourceFailure,
            onScan: runScan,
            onReviewAll: loadAllReadySources,
            onReview: { tool in
                if let url = tool.url { loadFromURL(url, hint: tool.source) }
            },
            onTermius: { confirmTermiusImport = true },
            onCLIExport: runTermiusCLIExport,
            onOpenApp: { NSWorkspace.shared.open($0) },
            onChooseFile: pickImportFile,
            onDrop: handleFileDrop,
            onClose: { dismiss() }
        )
    }

    private var reviewStep: some View {
        ImportReviewStep(
            items: parsedSessions,
            sourceName: sourceName,
            plan: plan,
            notes: reviewNotes,
            failureMessage: reviewFailure,
            selectedIDs: $selectedIDs,
            skipDuplicates: $skipDuplicates,
            includeSecrets: $includeSecrets,
            groupOverride: $groupOverride,
            onBack: { go(to: .source) },
            onImport: commit,
            onClose: { dismiss() }
        )
    }

    private var reviewNotes: [String] {
        var notes: [String] = []
        let missingKeyFile = parsedSessions.count(where: \.needsKeyFile)
        if missingKeyFile > 0 {
            notes.append("\(importCount(missingKeyFile)) \(missingKeyFile == 1 ? "uses an SSH key" : "use SSH keys") stored only in Termius. Look for \u{201C}Needs key file\u{201D} below, and choose one after importing.")
        }
        if unreadable > 0 {
            notes.append("\(importCount(unreadable)) could not be read and \(unreadable == 1 ? "is" : "are") not listed.")
        }
        return notes
    }

    private func go(to next: Step) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
            step = next
        }
    }

    private func startOver() {
        parsedSessions = []
        selectedIDs = []
        groupOverride = ""
        sourceFailure = nil
        go(to: .source)
        runScan()
    }

    private func commit() {
        let plan = plan
        var outcome = appState.commitImportedSessions(
            plan.sessions,
            includeSecrets: includeSecrets,
            groupOverride: groupOverride.isEmpty ? nil : groupOverride,
            overwriteDuplicates: !skipDuplicates
        )
        outcome.skipped += plan.skipped

        if outcome.imported == 0, outcome.failed > 0 {
            reviewFailure = "Nothing was imported. \(outcome.failureReason ?? "The hosts could not be saved.")"
            return
        }
        go(to: .done(outcome))
        AccessibilityNotification.Announcement("Imported \(importCount(outcome.imported))").post()
    }

    private func runScan() {
        isScanning = true
        Task {
            let results = await Task.detached(priority: .userInitiated) {
                LocalToolScanner.scan()
            }.value
            self.scannedTools = results
            self.isScanning = false
        }
    }

    private func loadAllReadySources() {
        let ready = scannedTools.filter(\.isDirectlyImportable)
        read("Reading \(importCount(ready.count, "source"))…") {
            LocalToolScanner.importAll(from: ready)
        } then: { items in
            let name = ready.count == 1 ? ready[0].name : "\(ready.count) sources"
            review(items, from: name)
        }
    }

    private func runTermiusLocalImport() {
        read("Reading Termius. If macOS asks for your Keychain, answer the prompt to continue.") {
            try TermiusLocalImporter.importFromThisMac()
        } then: { result in
            review(result.sessions, from: "Termius", unreadable: result.skipped)
        } retry: {
            confirmTermiusImport = true
        }
    }

    private func runTermiusCLIExport(cliPath: String) {
        read("Running the Termius CLI export…") {
            try LocalToolScanner.exportViaTermiusCLI(cliPath: cliPath)
        } then: { items in
            review(items, from: "Termius CLI")
        } retry: {
            runTermiusCLIExport(cliPath: cliPath)
        }
    }

    private func loadFromURL(_ url: URL, hint: ImportSource?) {
        let fileName = url.lastPathComponent
        read("Reading \(fileName)…", failurePrefix: "Could not read \(fileName). ") {
            try SessionImporter.importFromURL(url, hint: hint)
        } then: { items in
            review(items, from: fileName)
        }
    }

    /// Reads a source off the main thread, showing progress and errors on the source step.
    private func read<Value: Sendable>(
        _ message: String,
        failurePrefix: String = "",
        _ work: @escaping @Sendable () throws -> Value,
        then: @escaping @MainActor (Value) -> Void,
        retry: (@MainActor () -> Void)? = nil
    ) {
        guard busyMessage == nil else { return }
        sourceFailure = nil
        busyMessage = message
        Task {
            defer { busyMessage = nil }
            do {
                let value = try await Task.detached(priority: .userInitiated, operation: work).value
                then(value)
            } catch {
                sourceFailure = .init(message: failurePrefix + error.localizedDescription, retry: retry)
            }
        }
    }

    private func review(_ items: [ImportedSession], from name: String, unreadable: Int = 0) {
        guard !items.isEmpty else {
            sourceFailure = .init(message: "No hosts were found in \(name).")
            return
        }
        parsedSessions = items
        selectedIDs = Set(items.map(\.id))
        sourceName = name
        self.unreadable = unreadable
        skipDuplicates = true
        reviewFailure = nil
        go(to: .review)
    }

    private func pickImportFile() {
        let panel = NSOpenPanel()
        panel.title = "Import Sessions"
        panel.message = "Select a Termius (CSV/SSH Config/JSON), WinSCP (.ini), FileZilla (.xml), Cyberduck (.duck), Tabby (.yaml), SSH config, or NiscalaSCP JSON file."
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            loadFromURL(url, hint: nil)
        }
    }

    private func handleFileDrop(_ providers: [NSItemProvider]) -> Bool {
        guard busyMessage == nil, let provider = providers.first else { return false }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            var resolvedURL: URL?
            if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                resolvedURL = url
            } else if let url = item as? URL {
                resolvedURL = url
            }
            guard let url = resolvedURL else { return }
            Task { @MainActor in
                loadFromURL(url, hint: nil)
            }
        }
        return true
    }
}
