import AppKit
import CryptoKit
import Foundation
import MacSCPCore
import Observation

public struct GitHubReleaseInfo: Sendable {
    public let tagName: String
    public let version: SemVer
    public let title: String
    public let notes: String
    public let htmlURL: URL
    public let zipAssetURL: URL?
    public let zipAssetName: String?
    public let checksumsURL: URL?
}

public enum UpdateState: Equatable, Sendable {
    case idle
    case checking
    case upToDate(current: String)
    case updateAvailable(version: String)
    case downloading(progress: Double)
    case verifying
    case installing
    case failed(String)
}

@MainActor
@Observable
public final class GitHubUpdater {
    public static let repoOwner = "afifulh"
    public static let repoName = "NiscalaSCP"
    private static let skippedVersionKey = "niscalascp.skippedUpdateVersion"
    private static let cachedETagKey = "niscalascp.updaterETag"
    private static let cachedReleaseJSONKey = "niscalascp.updaterCachedReleaseJSON"

    public private(set) var state: UpdateState = .idle
    public private(set) var latestRelease: GitHubReleaseInfo?

    public var currentVersionString: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    public var currentVersion: SemVer {
        SemVer(string: currentVersionString) ?? SemVer(1, 0, 0)
    }

    public init() {}

    public func skipVersion(_ version: String) {
        UserDefaults.standard.set(version, forKey: Self.skippedVersionKey)
    }

    public func isVersionSkipped(_ version: String) -> Bool {
        UserDefaults.standard.string(forKey: Self.skippedVersionKey) == version
    }

    @discardableResult
    public func checkForUpdates(silent: Bool = false) async -> Bool {
        state = .checking
        guard let apiURL = URL(string: "https://api.github.com/repos/\(Self.repoOwner)/\(Self.repoName)/releases/latest") else {
            state = .failed("Invalid GitHub API URL.")
            return false
        }

        var req = URLRequest(url: apiURL)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("NiscalaSCP/\(currentVersionString)", forHTTPHeaderField: "User-Agent")
        if let etag = UserDefaults.standard.string(forKey: Self.cachedETagKey), !etag.isEmpty {
            req.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }
        req.timeoutInterval = 15

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                state = .failed("Invalid HTTP response.")
                return false
            }

            if http.statusCode == 304,
               let cachedData = UserDefaults.standard.data(forKey: Self.cachedReleaseJSONKey),
               let info = Self.parseReleaseInfo(from: cachedData) {
                return applyReleaseInfo(info, silent: silent)
            }

            if http.statusCode == 404 {
                state = silent ? .idle : .upToDate(current: currentVersionString)
                return false
            }

            if http.statusCode == 403 || http.statusCode == 429 {
                // GitHub REST API rate-limited; fall back to HTML redirect check (no API quota used).
                if let fallbackInfo = await checkViaRedirectFallback() {
                    return applyReleaseInfo(fallbackInfo, silent: silent)
                }
                state = silent ? .idle : .failed("GitHub API rate limit reached (HTTP \(http.statusCode)). Please try again later.")
                return false
            }

            guard http.statusCode == 200 else {
                state = silent ? .idle : .failed("GitHub API returned HTTP \(http.statusCode).")
                return false
            }

            if let etag = http.value(forHTTPHeaderField: "ETag") {
                UserDefaults.standard.set(etag, forKey: Self.cachedETagKey)
            }
            UserDefaults.standard.set(data, forKey: Self.cachedReleaseJSONKey)

            guard let info = Self.parseReleaseInfo(from: data) else {
                state = silent ? .idle : .failed("Unrecognized release payload from GitHub.")
                return false
            }
            return applyReleaseInfo(info, silent: silent)
        } catch {
            if let fallbackInfo = await checkViaRedirectFallback() {
                return applyReleaseInfo(fallbackInfo, silent: silent)
            }
            state = silent ? .idle : .failed(error.localizedDescription)
            return false
        }
    }

    private func applyReleaseInfo(_ info: GitHubReleaseInfo, silent: Bool) -> Bool {
        self.latestRelease = info
        if info.version > currentVersion {
            state = .updateAvailable(version: info.version.description)
            if silent && isVersionSkipped(info.version.description) {
                return false
            }
            return true
        } else {
            state = silent ? .idle : .upToDate(current: currentVersionString)
            return false
        }
    }

    private static func parseReleaseInfo(from data: Data) -> GitHubReleaseInfo? {
        guard let decoded = try? JSONDecoder().decode(GHReleaseDTO.self, from: data),
              let remoteVer = SemVer(string: decoded.tag_name) else {
            return nil
        }

        let zipAsset = decoded.assets.first {
            $0.name.lowercased().hasSuffix(".zip") && $0.name.lowercased().contains("niscalascp")
        } ?? decoded.assets.first { $0.name.lowercased().hasSuffix(".zip") }
        let sumAsset = decoded.assets.first { $0.name.uppercased().contains("SHA256") }

        return GitHubReleaseInfo(
            tagName: decoded.tag_name,
            version: remoteVer,
            title: decoded.name ?? decoded.tag_name,
            notes: decoded.body ?? "",
            htmlURL: URL(string: decoded.html_url) ?? URL(string: "https://github.com/\(repoOwner)/\(repoName)/releases")!,
            zipAssetURL: zipAsset.flatMap { URL(string: $0.browser_download_url) },
            zipAssetName: zipAsset?.name,
            checksumsURL: sumAsset.flatMap { URL(string: $0.browser_download_url) }
        )
    }

    /// Fallback that checks `/releases/latest` HTTP redirect to avoid unauthenticated API rate limits.
    private func checkViaRedirectFallback() async -> GitHubReleaseInfo? {
        guard let url = URL(string: "https://github.com/\(Self.repoOwner)/\(Self.repoName)/releases/latest") else {
            return nil
        }
        var req = URLRequest(url: url)
        req.httpMethod = "HEAD"
        req.setValue("NiscalaSCP/\(currentVersionString)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 12
        guard let (_, response) = try? await URLSession.shared.data(for: req),
              let finalURL = response.url,
              finalURL.path.contains("/releases/tag/") else {
            return nil
        }
        let tag = finalURL.lastPathComponent
        guard let remoteVer = SemVer(string: tag) else { return nil }
        let verStr = remoteVer.description
        let baseDownload = "https://github.com/\(Self.repoOwner)/\(Self.repoName)/releases/download/\(tag)"
        let zipName = "NiscalaSCP-\(verStr)-arm64.zip"
        return GitHubReleaseInfo(
            tagName: tag,
            version: remoteVer,
            title: "NiscalaSCP \(tag)",
            notes: "Detected via GitHub Releases (API rate limit fallback). View full release notes on GitHub.",
            htmlURL: finalURL,
            zipAssetURL: URL(string: "\(baseDownload)/\(zipName)"),
            zipAssetName: zipName,
            checksumsURL: URL(string: "\(baseDownload)/SHA256SUMS.txt")
        )
    }

    public func downloadAndInstall(onBeforeQuit: () -> Void) async {
        guard let release = latestRelease, let zipURL = release.zipAssetURL, let zipName = release.zipAssetName else {
            state = .failed("No downloadable .zip asset found in this GitHub release.")
            return
        }

        let stagingRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("NiscalaSCP-Update-\(UUID().uuidString)", isDirectory: true)
        let localZip = stagingRoot.appendingPathComponent(zipName)
        let unzipDir = stagingRoot.appendingPathComponent("extracted", isDirectory: true)

        do {
            try FileManager.default.createDirectory(at: unzipDir, withIntermediateDirectories: true)
            state = .downloading(progress: 0.05)

            let (downloadedTempURL, response) = try await URLSession.shared.download(from: zipURL)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                state = .failed("Failed to download update archive.")
                return
            }
            try FileManager.default.moveItem(at: downloadedTempURL, to: localZip)
            state = .downloading(progress: 1.0)

            // Verify SHA-256 against SHA256SUMS.txt if present in release assets
            state = .verifying
            if let checksumsURL = release.checksumsURL {
                let (sumData, _) = try await URLSession.shared.data(from: checksumsURL)
                if let sumText = String(data: sumData, encoding: .utf8) {
                    let expectedHash = Self.extractExpectedHash(for: zipName, from: sumText)
                    if let expectedHash {
                        let actualData = try Data(contentsOf: localZip)
                        let digest = SHA256.hash(data: actualData).map { String(format: "%02x", $0) }.joined()
                        if digest.lowercased() != expectedHash.lowercased() {
                            state = .failed("SHA-256 integrity check failed! Download aborted.")
                            try? FileManager.default.removeItem(at: stagingRoot)
                            return
                        }
                    }
                }
            }

            state = .installing

            // Extract on background thread using macOS ditto (preserves symlinks & resource forks)
            let zipPath = localZip.path
            let extractPath = unzipDir.path
            let exitStatus: Int32 = try await Task.detached(priority: .userInitiated) {
                let ditto = Process()
                ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                ditto.arguments = ["-x", "-k", zipPath, extractPath]
                try ditto.run()
                ditto.waitUntilExit()
                return ditto.terminationStatus
            }.value

            guard exitStatus == 0 else {
                state = .failed("Failed to extract update archive.")
                return
            }

            let extractedApp = unzipDir.appendingPathComponent("NiscalaSCP.app")
            guard FileManager.default.fileExists(atPath: extractedApp.path) else {
                state = .failed("NiscalaSCP.app not found inside update archive.")
                return
            }

            // Determine destination .app path (replace running .app bundle if running from .app)
            let currentBundleURL = Bundle.main.bundleURL
            let targetAppPath: String
            if currentBundleURL.pathExtension == "app" {
                targetAppPath = currentBundleURL.path
            } else {
                targetAppPath = "/Applications/NiscalaSCP.app"
            }

            // Write detached helper script to swap bundle after current PID exits
            let scriptURL = stagingRoot.appendingPathComponent("apply_update.sh")
            let pid = ProcessInfo.processInfo.processIdentifier
            let script = """
            #!/usr/bin/env bash
            set -e
            for _ in $(seq 1 50); do
                kill -0 \(pid) 2>/dev/null || break
                sleep 0.1
            done
            rm -rf "\(targetAppPath)"
            mv "\(extractedApp.path)" "\(targetAppPath)"
            xattr -dr com.apple.quarantine "\(targetAppPath)" 2>/dev/null || true
            rm -rf "\(stagingRoot.path)"
            sleep 0.4
            open "\(targetAppPath)"
            """
            try script.write(to: scriptURL, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: NSNumber(value: 0o755)], ofItemAtPath: scriptURL.path)

            onBeforeQuit()

            // Launch completely detached so it survives exit(0)
            let launcher = Process()
            launcher.executableURL = URL(fileURLWithPath: "/bin/bash")
            launcher.arguments = ["-c", "nohup \"\(scriptURL.path)\" </dev/null >/dev/null 2>&1 &"]
            try launcher.run()
            launcher.waitUntilExit()

            // Exit immediately even while modal UpdateSheet is presented
            exit(0)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private static func extractExpectedHash(for fileName: String, from checksumsText: String) -> String? {
        for line in checksumsText.split(whereSeparator: \.isNewline) {
            let parts = line.split(omittingEmptySubsequences: true, whereSeparator: \.isWhitespace)
            if parts.count >= 2 && String(parts[1]).hasSuffix(fileName) {
                return String(parts[0])
            }
        }
        return nil
    }
}

private struct GHReleaseDTO: Decodable {
    struct Asset: Decodable {
        let name: String
        let browser_download_url: String
    }
    let tag_name: String
    let name: String?
    let body: String?
    let html_url: String
    let assets: [Asset]
}
