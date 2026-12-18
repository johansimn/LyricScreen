import AppKit
import Combine
import Foundation

/// Pulls LyricScreen updates from GitHub Releases.
///
/// The Mac app updates itself from `LyricScreen.zip` on the latest release. With automatic checks
/// on it looks on launch and every few hours while running; with automatic installs on (the
/// default) a new release is downloaded, swapped in and relaunched without asking. Checks also run
/// on demand from the menu bar.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    static let autoCheckKey = "autoCheckUpdates"
    static let autoInstallKey = "autoInstallUpdates"
    private static let lastCheckKey = "lastUpdateCheckDate"
    private static let owner = "johansimn"
    private static let repo = "LyricScreen"
    private static let checkInterval: TimeInterval = 6 * 60 * 60

    private let defaults = UserDefaults.standard

    /// Check GitHub once a day on launch. Defaults to on.
    @Published var autoCheckEnabled: Bool {
        didSet {
            guard oldValue != autoCheckEnabled else { return }
            defaults.set(autoCheckEnabled, forKey: Self.autoCheckKey)
        }
    }

    /// Install a release found by an automatic check without asking. Defaults to on.
    @Published var autoInstallEnabled: Bool {
        didSet {
            guard oldValue != autoInstallEnabled else { return }
            defaults.set(autoInstallEnabled, forKey: Self.autoInstallKey)
        }
    }

    private var schedule: Timer?

    @Published private(set) var isChecking = false
    @Published private(set) var isInstalling = false
    @Published private(set) var lastCheckMessage: String?

    /// The running app's short version, for example `1.1.23`.
    let currentVersion: String

    private init() {
        autoCheckEnabled = (UserDefaults.standard.object(forKey: Self.autoCheckKey) as? Bool) ?? true
        autoInstallEnabled = (UserDefaults.standard.object(forKey: Self.autoInstallKey) as? Bool) ?? true
        currentVersion = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0"
    }

    // MARK: - Public actions

    /// Run a silent check when automatic checks are on and the last check is older than the interval.
    func autoCheckIfDue() {
        guard autoCheckEnabled, !isChecking, !isInstalling else { return }
        if let last = defaults.object(forKey: Self.lastCheckKey) as? Date,
           Date().timeIntervalSince(last) < Self.checkInterval - 300 {
            return
        }
        check(manual: false)
    }

    /// Check on launch, then again every few hours while the app runs.
    func startSchedule() {
        autoCheckIfDue()
        schedule?.invalidate()
        schedule = Timer.scheduledTimer(withTimeInterval: Self.checkInterval, repeats: true) { _ in
            Task { @MainActor in Updater.shared.autoCheckIfDue() }
        }
    }

    /// Check now and show the result in an alert. Used by the menu item and settings.
    func checkForUpdates() {
        check(manual: true)
    }

    // MARK: - Checking

    private func check(manual: Bool) {
        guard !isChecking, !isInstalling else { return }
        isChecking = true
        if manual { lastCheckMessage = "Checking GitHub for updates…" }
        publish()
        defaults.set(Date(), forKey: Self.lastCheckKey)

        Task { [weak self] in
            guard let self else { return }
            do {
                let release = try await self.fetchLatestRelease()
                self.isChecking = false
                if Self.isVersion(release.version, newerThan: self.currentVersion) {
                    self.lastCheckMessage = "LyricScreen \(release.version) is available."
                    self.publish()
                    if !manual, self.autoInstallEnabled, release.zipURL != nil {
                        self.install(release)
                    } else {
                        self.presentUpdate(release)
                    }
                } else {
                    self.lastCheckMessage = "LyricScreen \(self.currentVersion) is up to date."
                    self.publish()
                    if manual {
                        self.showInfo(
                            title: "LyricScreen is up to date",
                            message: "You have LyricScreen \(self.currentVersion). You are running the latest version from GitHub."
                        )
                    }
                }
            } catch {
                self.isChecking = false
                let reason = Self.friendlyMessage(for: error)
                self.lastCheckMessage = manual ? "Update check failed: \(reason)" : "Update check failed."
                self.publish()
                if manual {
                    self.showError(title: "Could not check for updates", message: reason)
                }
            }
        }
    }

    private func fetchLatestRelease() async throws -> UpdateRelease {
        let url = URL(string: "https://api.github.com/repos/\(Self.owner)/\(Self.repo)/releases/latest")!
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("LyricScreen/\(currentVersion) (macOS)", forHTTPHeaderField: "User-Agent")
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw UpdateError.message("GitHub did not send a valid response.")
        }
        if http.statusCode == 404 {
            throw UpdateError.message("No LyricScreen release was found on GitHub.")
        }
        if http.statusCode == 403 || http.statusCode == 429 {
            throw UpdateError.message("GitHub rate-limited the update check. Try again later.")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw UpdateError.message("GitHub returned status \(http.statusCode).")
        }

        let payload: GitHubRelease
        do {
            payload = try JSONDecoder().decode(GitHubRelease.self, from: data)
        } catch {
            throw UpdateError.message("GitHub sent release details that could not be read.")
        }

        let version = Self.normalizedVersion(payload.tagName)
        guard !version.isEmpty else {
            throw UpdateError.message("The latest GitHub release has no version tag.")
        }

        let assets = payload.assets ?? []
        let preferred = assets.first { $0.name.caseInsensitiveCompare("LyricScreen.zip") == .orderedSame }
            ?? assets.first { asset in
                let name = asset.name.lowercased()
                return name.hasSuffix(".zip")
                    && !name.contains("screenshot")
                    && !name.contains("source")
                    && !name.contains("4k")
            }

        let page = payload.htmlURL ?? URL(string: "https://github.com/\(Self.owner)/\(Self.repo)/releases/latest")!
        return UpdateRelease(
            tag: payload.tagName,
            version: version,
            notes: payload.body ?? "",
            pageURL: page,
            zipURL: preferred.flatMap { URL(string: $0.browserDownloadURL) },
            zipName: preferred?.name
        )
    }

    // MARK: - Prompting and installing

    private func presentUpdate(_ release: UpdateRelease) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "LyricScreen \(release.version) is available"
        alert.informativeText = Self.promptText(for: release, currentVersion: currentVersion)
        alert.alertStyle = .informational
        alert.addButton(withTitle: release.zipURL == nil ? "View on GitHub" : "Install Update")
        alert.addButton(withTitle: "Later")
        if release.zipURL != nil { alert.addButton(withTitle: "View on GitHub") }

        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            if release.zipURL == nil {
                open(release.pageURL)
            } else {
                confirmAndInstall(release)
            }
        } else if response == .alertThirdButtonReturn {
            open(release.pageURL)
        }
    }

    private func confirmAndInstall(_ release: UpdateRelease) {
        guard !isInstalling else { return }
        let alert = NSAlert()
        alert.messageText = "Install LyricScreen \(release.version)?"
        alert.informativeText = "LyricScreen will download the update from GitHub, replace this copy of the app, and reopen automatically. Your settings stay in place."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Install and Relaunch")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        install(release)
    }

    private func install(_ release: UpdateRelease) {
        guard let zipURL = release.zipURL else {
            open(release.pageURL)
            return
        }
        isInstalling = true
        lastCheckMessage = "Downloading LyricScreen \(release.version)…"
        publish()

        Task { [weak self] in
            guard let self else { return }
            do {
                let prepared = try await self.downloadAndPrepare(zipURL: zipURL)
                try self.launchInstallScript(prepared: prepared)
                self.lastCheckMessage = "Installing LyricScreen \(release.version)…"
                self.publish()
                // Give the helper script time to start, then quit so it can replace the app bundle.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    NSApp.terminate(nil)
                }
            } catch is CancellationError {
                // The user was shown the downloaded app because the current location is read-only.
                return
            } catch {
                self.isInstalling = false
                let reason = Self.friendlyMessage(for: error)
                self.lastCheckMessage = "Update failed: \(reason)"
                self.publish()
                self.showError(title: "Could not install the update", message: reason)
            }
        }
    }

    private struct PreparedInstall {
        let workDirectory: URL
        let downloadedApp: URL
        let destination: URL
        let staging: URL
    }

    private func downloadAndPrepare(zipURL: URL) async throws -> PreparedInstall {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("LyricScreenUpdate-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        do {
            let zip = work.appendingPathComponent("LyricScreen.zip")
            let (temporary, response) = try await URLSession.shared.download(from: zipURL)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                throw UpdateError.message("The update download failed (status \(status)).")
            }
            try fm.moveItem(at: temporary, to: zip)

            let extracted = work.appendingPathComponent("extracted", isDirectory: true)
            try fm.createDirectory(at: extracted, withIntermediateDirectories: true)
            try runTool("/usr/bin/ditto", ["-x", "-k", zip.path, extracted.path])

            guard let app = Self.findAppBundle(in: extracted) else {
                throw UpdateError.message("The downloaded update did not contain LyricScreen.app.")
            }
            let expectedID = Bundle.main.bundleIdentifier ?? "local.lyricscreen.app"
            let plistURL = app.appendingPathComponent("Contents/Info.plist")
            guard let plist = NSDictionary(contentsOf: plistURL),
                  let bundleID = plist["CFBundleIdentifier"] as? String,
                  bundleID == expectedID else {
                throw UpdateError.message("The downloaded app did not match LyricScreen.")
            }

            let destination = Bundle.main.bundleURL.standardizedFileURL
            let parent = destination.deletingLastPathComponent()
            let translocated = destination.path.contains("/AppTranslocation/")
            guard !translocated, fm.isWritableFile(atPath: parent.path) else {
                // Read-only location (mounted disk image, translocated app, or protected folder).
                NSWorkspace.shared.activateFileViewerSelecting([app])
                showInfo(
                    title: "Update downloaded",
                    message: "LyricScreen cannot replace itself in its current location. Drag \(app.lastPathComponent) from the Finder window to Applications to replace the old copy, then open it."
                )
                isInstalling = false
                lastCheckMessage = "Update downloaded. Drag it to Applications to finish."
                publish()
                throw CancellationError()
            }

            let staging = parent.appendingPathComponent(".LyricScreen-update-\(UUID().uuidString).app")
            if fm.fileExists(atPath: staging.path) { try? fm.removeItem(at: staging) }
            try fm.copyItem(at: app, to: staging)
            try runTool("/usr/bin/xattr", ["-dr", "com.apple.quarantine", staging.path], tolerateFailure: true)
            return PreparedInstall(workDirectory: work, downloadedApp: app, destination: destination, staging: staging)
        } catch {
            if !(error is CancellationError) {
                try? fm.removeItem(at: work)
            }
            throw error
        }
    }

    private func launchInstallScript(prepared: PreparedInstall) throws {
        let fm = FileManager.default
        let scriptURL = prepared.workDirectory.appendingPathComponent("install-update.sh")
        let backup = prepared.destination.deletingLastPathComponent()
            .appendingPathComponent(".LyricScreen-backup-\(UUID().uuidString).app")
        let pid = ProcessInfo.processInfo.processIdentifier
        let script = """
        #!/bin/sh
        # Wait for the running LyricScreen process to quit before swapping the app bundle.
        PID=\(pid)
        DEST=\(Self.shellQuote(prepared.destination.path))
        NEW=\(Self.shellQuote(prepared.staging.path))
        BACKUP=\(Self.shellQuote(backup.path))
        WORK=\(Self.shellQuote(prepared.workDirectory.path))
        i=0
        while kill -0 "$PID" 2>/dev/null && [ "$i" -lt 150 ]; do
          sleep 0.1
          i=$((i + 1))
        done
        rm -rf "$BACKUP"
        if [ -e "$DEST" ]; then
          mv "$DEST" "$BACKUP" || exit 1
        fi
        if mv "$NEW" "$DEST"; then
          xattr -dr com.apple.quarantine "$DEST" >/dev/null 2>&1 || true
          codesign --force --deep --sign - "$DEST" >/dev/null 2>&1 || true
          rm -rf "$BACKUP"
          rm -rf "$WORK"
          open "$DEST"
          exit 0
        fi
        if [ -e "$BACKUP" ]; then
          mv "$BACKUP" "$DEST" >/dev/null 2>&1 || true
        fi
        rm -rf "$WORK"
        exit 1
        """
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [scriptURL.path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    // MARK: - Alerts and helpers

    private func showInfo(title: String, message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private func showError(title: String, message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    private func publish() {
        // ObservableObject publishes automatically; this also refreshes any menu tracking state.
        if Thread.isMainThread {
            objectWillChange.send()
        } else {
            DispatchQueue.main.async { [weak self] in self?.objectWillChange.send() }
        }
    }

    private func runTool(_ path: String, _ arguments: [String], tolerateFailure: Bool = false) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        if !tolerateFailure, process.terminationStatus != 0 {
            throw UpdateError.message("\(URL(fileURLWithPath: path).lastPathComponent) failed (code \(process.terminationStatus)).")
        }
    }

    private static func findAppBundle(in directory: URL) -> URL? {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return nil }
        var found: URL?
        for case let url as URL in enumerator {
            if url.pathExtension.lowercased() == "app" {
                found = url
                break
            }
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                // Keep scanning nested folders such as LyricScreen/LyricScreen.app.
            }
        }
        return found
    }

    private static func promptText(for release: UpdateRelease, currentVersion: String) -> String {
        var text = "You have LyricScreen \(currentVersion). The latest GitHub release is \(release.version)."
        let notes = release.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !notes.isEmpty {
            let clipped = notes.count > 2500 ? String(notes.prefix(2500)) + "…" : notes
            text += "\n\n" + clipped
        }
        return text
    }

    private static func normalizedVersion(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("v") || value.hasPrefix("V") { value.removeFirst() }
        return value
    }

    /// Compare dotted numeric versions. A leading `v` and pre-release/build suffixes are ignored.
    static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        compareVersions(candidate, current) == .orderedDescending
    }

    static func compareVersions(_ lhs: String, _ rhs: String) -> ComparisonResult {
        func parts(_ value: String) -> [Int] {
            let clean = normalizedVersion(value)
            let core = clean.split(whereSeparator: { $0 == "-" || $0 == "+" }).first.map(String.init) ?? clean
            return core.split(separator: ".").map { segment in
                let digits = segment.prefix { $0.isNumber }
                return Int(digits) ?? 0
            }
        }
        let a = parts(lhs), b = parts(rhs)
        let count = max(a.count, b.count)
        for i in 0..<count {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y ? .orderedDescending : .orderedAscending }
        }
        return .orderedSame
    }

    private static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func friendlyMessage(for error: Error) -> String {
        if let update = error as? UpdateError { return update.message }
        if error is CancellationError { return "Cancelled." }
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain {
            switch ns.code {
            case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost:
                return "No internet connection. Check your network and try again."
            case NSURLErrorTimedOut:
                return "GitHub took too long to respond. Try again in a moment."
            case NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost, NSURLErrorDNSLookupFailed:
                return "Could not reach GitHub. Check your internet connection and try again."
            default:
                break
            }
        }
        return error.localizedDescription
    }
}

private enum UpdateError: Error {
    case message(String)
    var message: String {
        switch self { case .message(let text): return text }
    }
}

private struct UpdateRelease {
    let tag: String
    let version: String
    let notes: String
    let pageURL: URL
    let zipURL: URL?
    let zipName: String?
}

private struct GitHubRelease: Decodable {
    let tagName: String
    let body: String?
    let htmlURL: URL?
    let assets: [GitHubAsset]?

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case body
        case htmlURL = "html_url"
        case assets
    }
}

private struct GitHubAsset: Decodable {
    let name: String
    let browserDownloadURL: String

    enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadURL = "browser_download_url"
    }
}
