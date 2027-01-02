import Foundation
import UIKit

/// Thông tin phiên bản mới nhất tải từ nguồn SideStore JSON hoặc GitHub Releases.
struct AppReleaseInfo: Equatable {
    let version: String
    let buildVersion: String
    let releaseDate: String
    let releaseNotes: String
    let downloadURL: URL
    let sourceLabel: String
}

/// Dịch vụ kiểm tra và kích hoạt cập nhật ứng dụng không cần PC (miễn phí 100% qua SideStore / AltStore / GitHub Releases).
@MainActor
final class AppUpdateService: ObservableObject {
    static let shared = AppUpdateService()

    static let repoSlug = "thanhnhhn-ship-it/vietdo-watch"
    static let sideStoreSourceURLString = "https://raw.githubusercontent.com/thanhnhhn-ship-it/vietdo-watch/main/sidestore-source.json"
    static let githubReleasesAPIString = "https://api.github.com/repos/thanhnhhn-ship-it/vietdo-watch/releases/latest"
    static let githubReleasesPageURL = URL(string: "https://github.com/thanhnhhn-ship-it/vietdo-watch/releases")!

    @Published var isChecking: Bool = false
    @Published var latestRelease: AppReleaseInfo?
    @Published var hasUpdateAvailable: Bool = false
    @Published var statusMessage: String = "Nhấn để kiểm tra bản cập nhật mới nhất"
    @Published var lastCheckedAt: Date?

    var currentVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? AppAuthorInfo.version
    }

    var currentBuild: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "1"
    }

    var isBariStoreInstalled: Bool {
        guard let url = URL(string: "baristore://") else { return false }
        return UIApplication.shared.canOpenURL(url)
    }

    var isSideStoreInstalled: Bool {
        guard let url = URL(string: "sidestore://") else { return false }
        return UIApplication.shared.canOpenURL(url)
    }

    var isAltStoreInstalled: Bool {
        guard let url = URL(string: "altstore://") else { return false }
        return UIApplication.shared.canOpenURL(url)
    }

    private let session: URLSession

    private init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 12
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: cfg)
    }

    /// Kiểm tra bản cập nhật mới nhất (ưu tiên GitHub Releases rồi tới `sidestore-source.json`).
    func checkForUpdates(silent: Bool = false) async {
        isChecking = true
        if !silent {
            statusMessage = "Đang kiểm tra phiên bản mới trên GitHub..."
        }
        defer {
            isChecking = false
            lastCheckedAt = Date()
        }

        if let release = await fetchFromGitHubReleases() {
            applyRelease(release)
            return
        }

        if let sourceRelease = await fetchFromSideStoreSource() {
            applyRelease(sourceRelease)
            return
        }

        if !silent {
            statusMessage = "Chưa có bản phát hành IPA mới trên GitHub Releases (hoặc chưa có mạng)."
        }
    }

    /// Mở BariStore / SideStore trên iPhone để cài/cập nhật ngay tệp IPA mà không cần cắm PC.
    func openInstallInBariStore() {
        let ipaURLString = latestRelease?.downloadURL.absoluteString
            ?? "https://github.com/\(Self.repoSlug)/releases/latest/download/VietDoWatch-WatchReady.ipa"
        guard let encoded = ipaURLString.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return }

        if isBariStoreInstalled, let url = URL(string: "baristore://install?url=\(encoded)") {
            UIApplication.shared.open(url)
            return
        }
        if isSideStoreInstalled, let url = URL(string: "sidestore://install?url=\(encoded)") {
            UIApplication.shared.open(url)
            return
        }
        if isAltStoreInstalled, let url = URL(string: "altstore://install?url=\(encoded)") {
            UIApplication.shared.open(url)
            return
        }
        // Nếu chưa cài thì mở trực tiếp link tải IPA trên Safari
        if let directURL = URL(string: ipaURLString) {
            UIApplication.shared.open(directURL)
        }
    }

    func openInstallInSideStore() {
        openInstallInBariStore()
    }

    /// Thêm nguồn cập nhật ViệtĐồ vào BariStore / SideStore chỉ bằng 1 chạm.
    func openAddSourceInBariStore() {
        UIPasteboard.general.string = Self.sideStoreSourceURLString
        guard let encoded = Self.sideStoreSourceURLString.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return }

        if isBariStoreInstalled, let url = URL(string: "baristore://source?url=\(encoded)") {
            UIApplication.shared.open(url)
            return
        }
        if isSideStoreInstalled, let url = URL(string: "sidestore://source?url=\(encoded)") {
            UIApplication.shared.open(url)
            return
        }
        if isAltStoreInstalled, let url = URL(string: "altstore://source?url=\(encoded)") {
            UIApplication.shared.open(url)
            return
        }
        // Nếu chưa cài, mở trang hướng dẫn cài đặt BariStore
        if let docsURL = URL(string: "https://baristore.org") {
            UIApplication.shared.open(docsURL)
        }
    }

    func openAddSourceInSideStore() {
        openAddSourceInBariStore()
    }

    func copyBariStoreSourceURL() {
        UIPasteboard.general.string = Self.sideStoreSourceURLString
        statusMessage = "Đã sao chép link nguồn BariStore vào bộ nhớ tạm. Hãy mở BariStore dán link nguồn."
    }

    func copySideStoreSourceURL() {
        copyBariStoreSourceURL()
    }

    // MARK: - Private Fetchers

    private func applyRelease(_ release: AppReleaseInfo) {
        latestRelease = release
        let isNewer = Self.isVersionNewer(
            remoteVersion: release.version,
            remoteBuild: release.buildVersion,
            currentVersion: currentVersion,
            currentBuild: currentBuild
        )
        hasUpdateAvailable = isNewer
        if isNewer {
            statusMessage = "Đã có phiên bản mới v\(release.version) (Build \(release.buildVersion)) — sẵn sàng cập nhật ngay trên iPhone!"
        } else {
            statusMessage = "Bạn đang dùng phiên bản mới nhất (v\(currentVersion), Build \(currentBuild))."
        }
    }

    private func fetchFromGitHubReleases() async -> AppReleaseInfo? {
        guard let url = URL(string: Self.githubReleasesAPIString) else { return nil }
        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("VietDoWatch/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        guard let (data, response) = try? await session.data(for: req),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let assets = (json["assets"] as? [[String: Any]]) ?? []
        let ipaAsset = assets.first { asset in
            ((asset["name"] as? String) ?? "").lowercased().hasSuffix(".ipa")
        }
        guard let downloadStr = ipaAsset?["browser_download_url"] as? String,
              let downloadURL = URL(string: downloadStr) else {
            return nil
        }

        let rawTag = (json["tag_name"] as? String) ?? "2.1.0"
        let cleanVer = rawTag.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
        let buildNum = Self.extractBuildNumber(from: rawTag) ?? "99"
        let dateStr = String(((json["published_at"] as? String) ?? "").prefix(10))
        let notes = ((json["body"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        return AppReleaseInfo(
            version: cleanVer,
            buildVersion: buildNum,
            releaseDate: dateStr,
            releaseNotes: notes.isEmpty ? "Bản cập nhật mới nhất của ViệtĐồ G-Nav cho iPhone & Apple Watch." : notes,
            downloadURL: downloadURL,
            sourceLabel: "GitHub Releases"
        )
    }

    private func fetchFromSideStoreSource() async -> AppReleaseInfo? {
        guard let url = URL(string: Self.sideStoreSourceURLString) else { return nil }
        guard let (data, response) = try? await session.data(from: url),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let apps = json["apps"] as? [[String: Any]],
              let app = apps.first,
              let versions = app["versions"] as? [[String: Any]],
              let newest = versions.first,
              let version = newest["version"] as? String,
              let downloadStr = newest["downloadURL"] as? String,
              let downloadURL = URL(string: downloadStr) else {
            return nil
        }

        let build = (newest["buildVersion"] as? String) ?? "1"
        let dateStr = String(((newest["date"] as? String) ?? "").prefix(10))
        let notes = (newest["localizedDescription"] as? String) ?? ""

        return AppReleaseInfo(
            version: version,
            buildVersion: build,
            releaseDate: dateStr,
            releaseNotes: notes,
            downloadURL: downloadURL,
            sourceLabel: "BariStore Source"
        )
    }

    static func isVersionNewer(
        remoteVersion: String,
        remoteBuild: String,
        currentVersion: String,
        currentBuild: String
    ) -> Bool {
        let rParts = remoteVersion.split(separator: ".").compactMap { Int($0) }
        let cParts = currentVersion.split(separator: ".").compactMap { Int($0) }
        let maxCount = max(rParts.count, cParts.count)
        for i in 0..<maxCount {
            let r = i < rParts.count ? rParts[i] : 0
            let c = i < cParts.count ? cParts[i] : 0
            if r != c { return r > c }
        }
        let rB = Int(remoteBuild) ?? 0
        let cB = Int(currentBuild) ?? 0
        return rB > cB
    }

    private static func extractBuildNumber(from tag: String) -> String? {
        if let plusIdx = tag.firstIndex(of: "+") {
            let tail = tag[tag.index(after: plusIdx)...]
            let digits = tail.filter(\.isNumber)
            return digits.isEmpty ? nil : String(digits)
        }
        return nil
    }
}
