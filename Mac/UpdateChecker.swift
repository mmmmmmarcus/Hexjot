import AppKit

/// Looks for a newer Hexjot among the repository's GitHub releases. It only checks and points to
/// the download; installing the disk image stays with the user.
@MainActor
final class UpdateChecker: ObservableObject {
    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(version: String, download: URL)
        case failed(String)
    }

    static let latestReleaseURL = URL(string: "https://api.github.com/repos/mmmmmmarcus/Hexjot/releases/latest")!
    private static let automaticKey = "update.check-automatically"
    private static let lastCheckKey = "update.last-check"

    @Published private(set) var state: State = .idle
    @Published var checksAutomatically: Bool {
        didSet { defaults.set(checksAutomatically, forKey: Self.automaticKey) }
    }

    let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        checksAutomatically = defaults.object(forKey: Self.automaticKey) as? Bool ?? true
    }

    var statusText: String {
        switch state {
        case .idle:
            guard let last = defaults.object(forKey: Self.lastCheckKey) as? Date else { return "Not checked yet" }
            return "Last checked " + last.formatted(.relative(presentation: .named))
        case .checking: return "Checking…"
        case .upToDate: return "Hexjot \(currentVersion) is the latest version"
        case .available(let version, _): return "Hexjot \(version) is available"
        case .failed(let message): return "Couldn’t check for updates · " + message
        }
    }

    /// At most once a day, and only when automatic checks are on.
    func checkIfDue() {
        guard checksAutomatically else { return }
        let last = defaults.object(forKey: Self.lastCheckKey) as? Date ?? .distantPast
        guard Date().timeIntervalSince(last) > 24 * 60 * 60 else { return }
        Task { await check() }
    }

    func check() async {
        guard state != .checking else { return }
        state = .checking
        var request = URLRequest(url: Self.latestReleaseURL, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Hexjot", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            defaults.set(Date(), forKey: Self.lastCheckKey)
            // No release published yet: there is nothing newer than this build.
            if status == 404 { state = .upToDate; return }
            guard status == 200 else { state = .failed("GitHub returned \(status)"); return }
            let release = try JSONDecoder().decode(Release.self, from: data)
            let version = release.tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            if Self.isNewer(version, than: currentVersion) {
                let dmg = release.assets.first { $0.name.lowercased().hasSuffix(".dmg") }?.browserDownloadURL
                state = .available(version: version, download: dmg ?? release.htmlURL)
            } else {
                state = .upToDate
            }
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func checkFromMenu() async {
        await check()
        let alert = NSAlert()
        alert.messageText = statusText
        if case .available(let version, _) = state {
            alert.addButton(withTitle: "Download \(version)")
            alert.addButton(withTitle: NSLocalizedString("Cancel", comment: ""))
            if alert.runModal() == .alertFirstButtonReturn { download() }
        } else {
            alert.runModal()
        }
    }

    func download() {
        if case .available(_, let url) = state { NSWorkspace.shared.open(url) }
    }

    /// Compares dotted numeric versions, so 0.10.0 is newer than 0.9.1.
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = candidate.split(separator: ".").map { Int($0) ?? 0 }
        let b = current.split(separator: ".").map { Int($0) ?? 0 }
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0, y = index < b.count ? b[index] : 0
            if x != y { return x > y }
        }
        return false
    }

    private struct Release: Decodable {
        struct Asset: Decodable {
            let name: String
            let browserDownloadURL: URL
            enum CodingKeys: String, CodingKey {
                case name
                case browserDownloadURL = "browser_download_url"
            }
        }
        let tagName: String
        let htmlURL: URL
        let assets: [Asset]
        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case htmlURL = "html_url"
            case assets
        }
    }
}
