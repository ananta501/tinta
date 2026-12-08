import AppKit
import CryptoKit
import Foundation

// MARK: - Swappable Update Installer Strategy (1-Line Reversible)

enum AppUpdateInstallError: Error, LocalizedError {
    case unsupportedInstallLocation(String)
    case missingReleaseAsset
    case checksumMismatch
    case extractionFailed(String)
    case helperLaunchFailed(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedInstallLocation(let reason):
            return reason
        case .missingReleaseAsset:
            return "Release archive or SHA256SUMS.txt was not found on GitHub Releases."
        case .checksumMismatch:
            return "Downloaded update failed SHA-256 verification and was discarded."
        case .extractionFailed(let detail):
            return "Could not unpack update archive: \(detail)"
        case .helperLaunchFailed(let detail):
            return "Could not launch update installer: \(detail)"
        }
    }
}

enum AppUpdateInstallOutcome: Sendable {
    /// Update was verified, staged, and the swap-and-relaunch helper is running — caller should terminate the app.
    case stagedForRelaunch
    /// Strategy handed off to the browser (e.g. ManualBrowserUpdateInstaller).
    case openedExternally
}

/// Swappable update-installer interface.
/// To switch to Sparkle or revert to manual `.dmg` downloads later, simply change
/// `AppUpdateInstallerRegistry.active` (1 line) without touching any UI or ViewModel code.
protocol AppUpdateInstallerStrategy: Sendable {
    var actionButtonTitle: String { get }
    func install(
        update: AvailableUpdateInfo,
        onStatus: @escaping @Sendable (String) -> Void
    ) async throws -> AppUpdateInstallOutcome
}

enum AppUpdateInstallerRegistry {
    /// Change this single line to `ManualBrowserUpdateInstaller()` (or a future `SparkleUpdateInstaller()`)
    /// to switch update delivery mechanisms cleanly.
    static let active: any AppUpdateInstallerStrategy = GitHubZipSelfUpdateInstaller()
}

// MARK: - Strategy 1: Manual Browser Download (Fallback / Reversible Baseline)

struct ManualBrowserUpdateInstaller: AppUpdateInstallerStrategy {
    var actionButtonTitle: String { "Download" }

    func install(
        update: AvailableUpdateInfo,
        onStatus: @escaping @Sendable (String) -> Void
    ) async throws -> AppUpdateInstallOutcome {
        let url = update.dmgDownloadURL ?? update.releaseURL
        await MainActor.run {
            _ = NSWorkspace.shared.open(url)
        }
        onStatus("Opened download page for v\(update.version).")
        return .openedExternally
    }
}

// MARK: - Strategy 2: SHA-256-Verified 1-Click GitHub Zip Self-Updater

struct GitHubZipSelfUpdateInstaller: AppUpdateInstallerStrategy {
    var actionButtonTitle: String { "Update & Relaunch" }

    func install(
        update: AvailableUpdateInfo,
        onStatus: @escaping @Sendable (String) -> Void
    ) async throws -> AppUpdateInstallOutcome {
        let currentAppURL = Bundle.main.bundleURL.standardizedFileURL
        try Self.validateWritableAppLocation(currentAppURL)

        guard let zipURL = update.zipDownloadURL,
              let checksumsURL = update.checksumsURL,
              Self.isTrustedReleaseURL(zipURL),
              Self.isTrustedReleaseURL(checksumsURL) else {
            throw AppUpdateInstallError.missingReleaseAsset
        }

        // 1. Fetch official SHA256SUMS.txt from the GitHub Release
        onStatus("Fetching SHA-256 manifest for v\(update.version)…")
        let manifestData = try await Self.downloadData(from: checksumsURL)
        let manifestText = String(decoding: manifestData, as: UTF8.self)
        let expectedZipName = zipURL.lastPathComponent
        guard let expectedHash = Self.parseExpectedSHA256(from: manifestText, filename: expectedZipName) else {
            throw AppUpdateInstallError.missingReleaseAsset
        }

        // 2. Download the release .zip archive
        onStatus("Downloading Tinta v\(update.version)…")
        let zipData = try await Self.downloadData(from: zipURL)

        // 3. Strictly verify SHA-256 before touching any files
        onStatus("Verifying SHA-256 checksum…")
        let actualHash = Self.sha256Hex(of: zipData)
        guard actualHash == expectedHash else {
            throw AppUpdateInstallError.checksumMismatch
        }

        // 4. Unpack into an isolated temp staging directory via macOS native `ditto` (async, non-blocking)
        onStatus("Unpacking Tinta v\(update.version)…")
        let fm = FileManager.default
        let stageRoot = fm.temporaryDirectory.appendingPathComponent("tinta-update-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stageRoot, withIntermediateDirectories: true)
        var helperLaunched = false
        defer {
            if !helperLaunched {
                try? fm.removeItem(at: stageRoot)
            }
        }

        let localZip = stageRoot.appendingPathComponent(expectedZipName)
        try zipData.write(to: localZip, options: .atomic)

        let unpackDir = stageRoot.appendingPathComponent("unpacked", isDirectory: true)
        try fm.createDirectory(at: unpackDir, withIntermediateDirectories: true)

        let extracted = await runExternalProcessAsync(
            executablePath: "/usr/bin/ditto",
            arguments: ["-x", "-k", localZip.path, unpackDir.path]
        )
        guard extracted else {
            throw AppUpdateInstallError.extractionFailed("ditto could not unpack archive.")
        }

        guard let stagedAppURL = Self.findAppBundle(in: unpackDir) else {
            throw AppUpdateInstallError.extractionFailed("Tinta.app not found inside archive.")
        }
        let stagedBinary = stagedAppURL.appendingPathComponent("Contents/MacOS/Tinta")
        guard fm.isExecutableFile(atPath: stagedBinary.path) else {
            throw AppUpdateInstallError.extractionFailed("Extracted app executable is missing or not runnable.")
        }

        // 5. Spawn a tiny detached helper that waits for this PID to exit, swaps the bundle atomically
        //    (with automatic rollback if the move fails), strips quarantine, cleans staging files, and relaunches.
        onStatus("Installing v\(update.version) & relaunching…")
        try Self.launchSwapAndRelaunchHelper(
            currentPID: ProcessInfo.processInfo.processIdentifier,
            stagedAppURL: stagedAppURL,
            targetAppURL: currentAppURL,
            stageRootURL: stageRoot
        )
        helperLaunched = true

        return .stagedForRelaunch
    }

    // MARK: - Pure Security & Parsing Helpers (Unit-Tested)

    static func isTrustedReleaseURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased() else { return false }
        return host == "github.com"
            || host.hasSuffix(".github.com")
            || host == "githubusercontent.com"
            || host.hasSuffix(".githubusercontent.com")
    }

    static func validateWritableAppLocation(_ appURL: URL) throws {
        let path = appURL.path
        guard path.hasSuffix(".app") else {
            throw AppUpdateInstallError.unsupportedInstallLocation(
                "In-place updates require running Tinta.app (not a bare binary)."
            )
        }
        if path.contains("/AppTranslocation/") || path.hasPrefix("/Volumes/") {
            throw AppUpdateInstallError.unsupportedInstallLocation(
                "Move Tinta.app into /Applications first to use 1-click updates."
            )
        }
        let parentDir = appURL.deletingLastPathComponent().path
        guard Darwin.access(parentDir, W_OK) == 0 else {
            throw AppUpdateInstallError.unsupportedInstallLocation(
                "Tinta does not have write permission to \(parentDir)."
            )
        }
    }

    static func parseExpectedSHA256(from manifest: String, filename: String) -> String? {
        for rawLine in manifest.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let parts = line.split(maxSplits: 1, whereSeparator: \.isWhitespace)
            guard parts.count == 2 else { continue }
            let hash = String(parts[0]).lowercased()
            let file = String(parts[1]).trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "*")))
            if file == filename && hash.count == 64 && hash.allSatisfy(\.isHexDigit) {
                return hash
            }
        }
        return nil
    }

    static func sha256Hex(of data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func downloadData(from url: URL) async throws -> Data {
        var req = URLRequest(url: url)
        req.timeoutInterval = 60
        req.setValue("Tinta-Updater/\(TintaVersion.current)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw AppUpdateInstallError.extractionFailed("Download failed (HTTP \(http.statusCode)).")
        }
        return data
    }

    private static func findAppBundle(in directory: URL) -> URL? {
        let fm = FileManager.default
        if let items = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            if let direct = items.first(where: { $0.lastPathComponent == "Tinta.app" }) {
                return direct
            }
            for item in items {
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: item.path, isDirectory: &isDir), isDir.boolValue {
                    if let nested = try? fm.contentsOfDirectory(at: item, includingPropertiesForKeys: nil),
                       let found = nested.first(where: { $0.lastPathComponent == "Tinta.app" }) {
                        return found
                    }
                }
            }
        }
        return nil
    }

    private static func launchSwapAndRelaunchHelper(
        currentPID: Int32,
        stagedAppURL: URL,
        targetAppURL: URL,
        stageRootURL: URL
    ) throws {
        let script = """
        trap '' HUP
        PID="$1"
        STAGED="$2"
        TARGET="$3"
        STAGE_ROOT="$4"
        BACKUP="${TARGET}.tinta-backup"

        i=0
        while kill -0 "$PID" 2>/dev/null && [ $i -lt 150 ]; do
            sleep 0.1
            i=$((i + 1))
        done

        rm -rf "$BACKUP" 2>/dev/null || true
        if [ -d "$TARGET" ]; then
            mv "$TARGET" "$BACKUP" || exit 1
        fi

        if mv "$STAGED" "$TARGET"; then
            rm -rf "$BACKUP" "$STAGE_ROOT" 2>/dev/null || true
            xattr -dr com.apple.quarantine "$TARGET" 2>/dev/null || true
            open "$TARGET"
        else
            if [ -d "$BACKUP" ]; then
                mv "$BACKUP" "$TARGET" 2>/dev/null || true
            fi
            rm -rf "$STAGE_ROOT" 2>/dev/null || true
            exit 1
        fi
        """

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
        proc.arguments = [
            "-c",
            script,
            "tinta-updater",
            String(currentPID),
            stagedAppURL.path,
            targetAppURL.path,
            stageRootURL.path
        ]
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
        } catch {
            throw AppUpdateInstallError.helperLaunchFailed(error.localizedDescription)
        }
    }
}
