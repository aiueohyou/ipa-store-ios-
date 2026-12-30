import Foundation

struct StoreSource: Identifiable, Codable, Hashable {
    var id: String { url }
    var name: String
    var url: String
    var isStandard: Bool = false
}

struct StoreApp: Identifiable, Hashable {
    var id: String { bundleID + "|" + downloadURL }
    var name: String
    var bundleID: String
    var developer: String
    var subtitle: String
    var description: String
    var iconURL: String
    var version: String
    var versionDate: String
    var downloadURL: String
    var size: Int64
    var sourceName: String
    var isCustom: Bool = false

    var sizeText: String {
        if size <= 0 { return "サイズ不明" }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
    var dateText: String {
        if versionDate.isEmpty { return "日付不明" }
        let formatters = ["yyyy-MM-dd'T'HH:mm:ssZ", "yyyy-MM-dd'T'HH:mm:ss.SSSZ", "yyyy-MM-dd"]
        for f in formatters {
            let df = DateFormatter()
            df.dateFormat = f
            df.locale = Locale(identifier: "en_US_POSIX")
            if let d = df.date(from: versionDate) {
                let out = DateFormatter()
                out.dateStyle = .medium
                out.locale = Locale(identifier: "ja_JP")
                return out.string(from: d)
            }
        }
        return versionDate
    }
    var category: String {
        let alt = ["yattee", "opaline", "bitchord", "spotube", "helio", "pixap", "aidoku", "fladder", "vrcm", "hackers", "winston"]
        let lower = name.lowercased()
        if alt.contains(where: { lower.contains($0) }) { return "代替アプリ" }
        let emu = ["utm", "delta", "provenance", "ppsspp", "dolphin", "pojav", "retroarch", "flycast", "ish", "henge"]
        if emu.contains(where: { lower.contains($0) }) { return "エミュレータ" }
        let tool = ["altstore", "sidestore", "livecontainer", "feather", "esign", "scarlet"]
        if tool.contains(where: { lower.contains($0) }) { return "ツール" }
        return "その他"
    }
}

enum StandardSources {
    static let all: [StoreSource] = [
        StoreSource(name: "AltGallery", url: "https://raw.githubusercontent.com/bebound/AltGallery/refs/heads/master/all-apps.json", isStandard: true),
        StoreSource(name: "AltStore", url: "https://apps.altstore.io", isStandard: true),
        StoreSource(name: "SideStore", url: "https://apps.sidestore.io/", isStandard: true),
        StoreSource(name: "UTM", url: "https://alt.getutm.app", isStandard: true),
        StoreSource(name: "iSH", url: "https://ish.app/altstore.json", isStandard: true),
        StoreSource(name: "DolphiniOS", url: "https://altstore.oatmealdome.me", isStandard: true),
        StoreSource(name: "Yattee", url: "https://dl.yattee.stream/altstore.json", isStandard: true),
        StoreSource(name: "Helio", url: "https://sozercan.github.io/helio/source.json", isStandard: true)
    ]
}

@MainActor
final class StoreViewModel: ObservableObject {
    @Published var apps: [StoreApp] = []
    @Published var sources: [StoreSource] = []
    @Published var customApps: [StoreApp] = []
    @Published var favorites: Set<String> = []
    @Published var isLoading = false
    @Published var errorMessage: String?

    private let defaults = UserDefaults.standard

    init() {
        favorites = Set(defaults.stringArray(forKey: "favorites") ?? [])
        if let data = defaults.data(forKey: "customSources"),
           let decoded = try? JSONDecoder().decode([StoreSource].self, from: data) {
            sources = StandardSources.all + decoded
        } else {
            sources = StandardSources.all
        }
        if let data = defaults.data(forKey: "customApps"),
           let decoded = try? JSONDecoder().decode([CustomApp].self, from: data) {
            customApps = decoded.map { $0.storeApp }
        }
    }

    struct CustomApp: Codable {
        var name: String
        var url: String
        var storeApp: StoreApp {
            StoreApp(name: name, bundleID: "custom." + name, developer: "カスタム", subtitle: "", description: "自分で追加したIPA", iconURL: "", version: "", versionDate: "", downloadURL: url, size: 0, sourceName: "カスタム", isCustom: true)
        }
    }

    func toggleFavorite(_ app: StoreApp) {
        if favorites.contains(app.id) { favorites.remove(app.id) } else { favorites.insert(app.id) }
        defaults.set(Array(favorites), forKey: "favorites")
    }

    func addSource(name: String, url: String) {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !sources.contains(where: { $0.url == trimmed }) else { return }
        sources.append(StoreSource(name: name.isEmpty ? trimmed : name, url: trimmed))
        saveCustomSources()
        Task { await refresh() }
    }

    func deleteSource(_ source: StoreSource) {
        guard !source.isStandard else { return }
        sources.removeAll { $0.url == source.url }
        saveCustomSources()
        Task { await refresh() }
    }

    private func saveCustomSources() {
        let custom = sources.filter { !$0.isStandard }
        if let data = try? JSONEncoder().encode(custom) {
            defaults.set(data, forKey: "customSources")
        }
    }

    func addCustomApp(name: String, url: String) {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let item = CustomApp(name: name.isEmpty ? "カスタムIPA" : name, url: trimmed)
        customApps.append(item.storeApp)
        let all = customApps.map { CustomApp(name: $0.name, url: $0.downloadURL) }
        if let data = try? JSONEncoder().encode(all) {
            defaults.set(data, forKey: "customApps")
        }
    }

    func deleteCustomApp(_ app: StoreApp) {
        customApps.removeAll { $0.id == app.id }
        let all = customApps.map { CustomApp(name: $0.name, url: $0.downloadURL) }
        if let data = try? JSONEncoder().encode(all) {
            defaults.set(data, forKey: "customApps")
        }
    }

    func refresh() async {
        isLoading = true
        errorMessage = nil
        var collected: [StoreApp] = []
        var seen = Set<String>()
        var failures: [String] = []

        await withTaskGroup(of: (StoreSource, [StoreApp]?).self) { group in
            for source in sources {
                group.addTask {
                    let result = await Self.fetch(source: source)
                    return (source, result)
                }
            }
            for await (source, result) in group {
                if let result {
                    for app in result where !app.downloadURL.isEmpty {
                        let key = app.bundleID.lowercased() + "|" + app.name.lowercased()
                        if !seen.contains(key) {
                            seen.insert(key)
                            collected.append(app)
                        }
                    }
                } else {
                    failures.append(source.name)
                }
            }
        }

        collected.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        apps = collected
        isLoading = false
        if !failures.isEmpty {
            errorMessage = "取得できなかったソース: " + failures.joined(separator: ", ")
        }
    }

    nonisolated private static func fetch(source: StoreSource) async -> [StoreApp]? {
        guard let url = URL(string: source.url) else { return nil }
        var request = URLRequest(url: url)
        request.setValue("IPAStore/1.0", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 30
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawApps = json["apps"] as? [[String: Any]] else {
            return nil
        }
        let sourceName = (json["name"] as? String) ?? source.name
        return rawApps.compactMap { raw in parse(raw: raw, sourceName: sourceName) }
    }

    nonisolated private static func parse(raw: [String: Any], sourceName: String) -> StoreApp? {
        guard let name = raw["name"] as? String else { return nil }
        var version = raw["version"] as? String ?? ""
        var versionDate = raw["versionDate"] as? String ?? ""
        var downloadURL = raw["downloadURL"] as? String ?? ""
        var size: Int64 = (raw["size"] as? NSNumber)?.int64Value ?? 0

        if let versions = raw["versions"] as? [[String: Any]], let latest = versions.first {
            if version.isEmpty { version = latest["version"] as? String ?? "" }
            if versionDate.isEmpty { versionDate = latest["date"] as? String ?? "" }
            if downloadURL.isEmpty { downloadURL = latest["downloadURL"] as? String ?? "" }
            if size == 0 { size = (latest["size"] as? NSNumber)?.int64Value ?? 0 }
        }
        guard !downloadURL.isEmpty else { return nil }
        return StoreApp(
            name: name,
            bundleID: raw["bundleIdentifier"] as? String ?? name,
            developer: raw["developerName"] as? String ?? "",
            subtitle: raw["subtitle"] as? String ?? "",
            description: raw["localizedDescription"] as? String ?? "",
            iconURL: raw["iconURL"] as? String ?? "",
            version: version,
            versionDate: versionDate,
            downloadURL: downloadURL,
            size: size,
            sourceName: sourceName
        )
    }
}
