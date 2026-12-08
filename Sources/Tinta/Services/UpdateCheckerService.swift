import AppKit
import Foundation

struct AvailableUpdateInfo: Equatable, Sendable {
    let version: String
    let releaseURL: URL
    let dmgDownloadURL: URL?
    let zipDownloadURL: URL?
    let checksumsURL: URL?

    init(
        version: String,
        releaseURL: URL,
        dmgDownloadURL: URL? = nil,
        zipDownloadURL: URL? = nil,
        checksumsURL: URL? = nil
    ) {
        self.version = version
        self.releaseURL = releaseURL
        self.dmgDownloadURL = dmgDownloadURL
        self.zipDownloadURL = zipDownloadURL
        self.checksumsURL = checksumsURL
    }
}

/// Privacy-first GitHub Releases update checker.
/// Makes ZERO network requests unless the user explicitly clicks "Check for Updates…" or opts into auto-checking in Settings.
@MainActor
final class UpdateCheckerService: ObservableObject {
    static let shared = UpdateCheckerService()

    nonisolated static let latestReleaseAPIURL = URL(string: "https://api.github.com/repos/ananta501/tinta/releases/latest")!
    nonisolated static let latestReleaseWebURL = URL(string: "https://github.com/ananta501/tinta/releases/latest")!

    private let autoCheckStorageKey = "tinta.autoCheckUpdates.v1"

    @Published private(set) var isChecking: Bool = false
    @Published private(set) var isInstalling: Bool = false
    @Published var availableUpdate: AvailableUpdateInfo? = nil
    @Published private(set) var lastStatusMessage: String? = nil
    @Published private(set) var installStatusMessage: String? = nil
    @Published private(set) var installErrorMessage: String? = nil
    @Published var autoCheckEnabled: Bool {
        didSet {
            UserDefaults.standard.set(autoCheckEnabled, forKey: autoCheckStorageKey)
        }
    }

    var installActionTitle: String {
        AppUpdateInstallerRegistry.active.actionButtonTitle
    }

    private init() {
        self.autoCheckEnabled = UserDefaults.standard.bool(forKey: autoCheckStorageKey)
    }

    func checkOnLaunchIfOptedIn() {
        guard autoCheckEnabled else { return }
        checkForUpdates(userInitiated: false)
    }

    func checkForUpdates(userInitiated: Bool, completion: ((String?) -> Void)? = nil) {
        guard !isChecking else { return }
        isChecking = true
        lastStatusMessage = userInitiated ? "Checking GitHub Releases…" : nil

        Task {
            defer {
                self.isChecking = false
            }
            var request = URLRequest(url: Self.latestReleaseAPIURL)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("Tinta/\(TintaVersion.current)", forHTTPHeaderField: "User-Agent")
            request.timeoutInterval = 8

            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                    let msg = "Could not reach GitHub Releases"
                    if userInitiated { self.lastStatusMessage = msg }
                    completion?(userInitiated ? msg : nil)
                    return
                }
                guard let parsed = Self.parseLatestReleaseJSON(data) else {
                    let msg = "No published release found yet"
                    if userInitiated { self.lastStatusMessage = msg }
                    completion?(userInitiated ? msg : nil)
                    return
                }
                if Self.isVersion(parsed.version, newerThan: TintaVersion.current) {
                    self.availableUpdate = parsed
                    let msg = "Update v\(parsed.version) available!"
                    self.lastStatusMessage = msg
                    completion?(msg)
                } else {
                    self.availableUpdate = nil
                    let msg = "Tinta v\(TintaVersion.current) is up to date"
                    if userInitiated { self.lastStatusMessage = msg }
                    completion?(userInitiated ? msg : nil)
                }
            } catch {
                let msg = "Update check failed (offline)"
                if userInitiated { self.lastStatusMessage = msg }
                completion?(userInitiated ? msg : nil)
            }
        }
    }

    func openDownloadPage() {
        let url = availableUpdate?.dmgDownloadURL ?? availableUpdate?.releaseURL ?? Self.latestReleaseWebURL
        NSWorkspace.shared.open(url)
    }

    func installAvailableUpdate() {
        guard !isInstalling, let update = availableUpdate else { return }
        isInstalling = true
        installErrorMessage = nil
        installStatusMessage = "Preparing v\(update.version)…"

        let installer = AppUpdateInstallerRegistry.active
        Task {
            do {
                let outcome = try await installer.install(update: update) { status in
                    Task { @MainActor in
                        UpdateCheckerService.shared.installStatusMessage = status
                    }
                }
                switch outcome {
                case .stagedForRelaunch:
                    self.installStatusMessage = "Relaunching into Tinta v\(update.version)…"
                    try? await Task.sleep(nanoseconds: 180_000_000)
                    NSApp.terminate(nil)
                case .openedExternally:
                    self.isInstalling = false
                    self.lastStatusMessage = "Opened download for v\(update.version)"
                    self.installStatusMessage = nil
                }
            } catch {
                self.isInstalling = false
                self.installStatusMessage = nil
                self.installErrorMessage = error.localizedDescription
            }
        }
    }

    func dismissBanner() {
        guard !isInstalling else { return }
        availableUpdate = nil
        installErrorMessage = nil
        installStatusMessage = nil
    }

    // MARK: - Pure Semantic Version & JSON Helpers (Unit-Tested)

    nonisolated static func parseLatestReleaseJSON(_ data: Data) -> AvailableUpdateInfo? {
        struct GHAsset: Decodable {
            let name: String
            let browser_download_url: String
        }
        struct GHRelease: Decodable {
            let tag_name: String
            let html_url: String?
            let assets: [GHAsset]?
        }
        guard let decoded = try? JSONDecoder().decode(GHRelease.self, from: data) else { return nil }
        let cleaned = normalizedVersionString(decoded.tag_name)
        guard !cleaned.isEmpty else { return nil }
        let url = decoded.html_url.flatMap(URL.init(string:)) ?? latestReleaseWebURL

        var dmgURL: URL? = nil
        var zipURL: URL? = nil
        var checksumsURL: URL? = nil
        if let assets = decoded.assets {
            for asset in assets {
                guard let dlURL = URL(string: asset.browser_download_url) else { continue }
                let lower = asset.name.lowercased()
                if dmgURL == nil && lower.hasSuffix(".dmg") {
                    dmgURL = dlURL
                } else if zipURL == nil && lower.hasSuffix(".zip") {
                    zipURL = dlURL
                } else if checksumsURL == nil && lower == "sha256sums.txt" {
                    checksumsURL = dlURL
                }
            }
        }

        return AvailableUpdateInfo(
            version: cleaned,
            releaseURL: url,
            dmgDownloadURL: dmgURL,
            zipDownloadURL: zipURL,
            checksumsURL: checksumsURL
        )
    }

    nonisolated static func normalizedVersionString(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            return String(trimmed.dropFirst())
        }
        return trimmed
    }

    nonisolated static func isVersion(_ remote: String, newerThan local: String) -> Bool {
        let rParts = normalizedVersionString(remote).split(separator: ".").map { Int($0) ?? 0 }
        let lParts = normalizedVersionString(local).split(separator: ".").map { Int($0) ?? 0 }
        let count = max(rParts.count, lParts.count)
        for i in 0..<count {
            let rv = i < rParts.count ? rParts[i] : 0
            let lv = i < lParts.count ? lParts[i] : 0
            if rv != lv {
                return rv > lv
            }
        }
        return false
    }
}
