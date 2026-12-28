import Foundation
import MacSCPCore

public enum SSHTerminalLauncher {
    /// Opens macOS Terminal.app with an SSH session directly in the active remote directory.
    public static func openTerminal(profile: ConnectionProfile, remotePath: String) throws {
        guard profile.protocolType == .sftp || profile.protocolType == .scp else {
            throw MacSCPError.unsupportedOperation("SSH Terminal is only available for SFTP and SCP sessions.")
        }

        var sshParts: [String] = ["ssh"]
        if profile.port != 22 {
            sshParts += ["-p", "\(profile.port)"]
        }
        if case .privateKey(let keyPath) = profile.authMethod, !keyPath.isEmpty {
            let expanded = NSString(string: keyPath).expandingTildeInPath
            sshParts += ["-i", PathUtilities.posixShellQuote(expanded)]
        }

        let target = profile.username.isEmpty ? profile.host : "\(profile.username)@\(profile.host)"
        sshParts.append(PathUtilities.posixShellQuote(target))

        let quotedDir = PathUtilities.posixShellQuote(PathUtilities.normalizeRemotePath(remotePath))
        let remoteCmd = "cd \(quotedDir) && exec \\$SHELL -l"
        sshParts += ["-t", PathUtilities.posixShellQuote(remoteCmd)]

        let fullCommand = sshParts.joined(separator: " ")
        let escapedForAppleScript = fullCommand
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")

        let script = """
        tell application "Terminal"
            activate
            do script "\(escapedForAppleScript)"
        end tell
        """

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", script]
        try proc.run()
    }
}
