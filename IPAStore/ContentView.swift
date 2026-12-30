import SwiftUI
import UIKit

struct ContentView: View {
    @StateObject private var vm = StoreViewModel()
    @State private var search = ""
    @State private var category = "すべて"
    @State private var favoritesOnly = false
    @State private var showSources = false
    @State private var showAdd = false

    let categories = ["すべて", "代替アプリ", "エミュレータ", "ツール", "その他", "カスタム"]

    var filtered: [StoreApp] {
        var list = vm.apps + vm.customApps
        if category == "カスタム" {
            list = vm.customApps
        } else if category != "すべて" {
            list = list.filter { $0.category == category }
        }
        if favoritesOnly {
            list = list.filter { vm.favorites.contains($0.id) }
        }
        if !search.isEmpty {
            list = list.filter {
                $0.name.localizedCaseInsensitiveContains(search) ||
                $0.developer.localizedCaseInsensitiveContains(search) ||
                $0.subtitle.localizedCaseInsensitiveContains(search) ||
                $0.description.localizedCaseInsensitiveContains(search)
            }
        }
        return list
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(categories, id: \.self) { c in
                            Button(c) { category = c }
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(category == c ? Color.primary : Color.clear)
                                .foregroundColor(category == c ? Color(UIColor.systemBackground) : Color.primary)
                                .overlay(Capsule().stroke(Color.primary.opacity(0.35), lineWidth: 1))
                                .clipShape(Capsule())
                        }
                        Button {
                            favoritesOnly.toggle()
                        } label: {
                            Label("お気に入り", systemImage: favoritesOnly ? "heart.fill" : "heart")
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(favoritesOnly ? Color.primary : Color.clear)
                                .foregroundColor(favoritesOnly ? Color(UIColor.systemBackground) : Color.primary)
                                .overlay(Capsule().stroke(Color.primary.opacity(0.35), lineWidth: 1))
                                .clipShape(Capsule())
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 10)
                }
                Divider()

                if vm.isLoading && vm.apps.isEmpty {
                    Spacer()
                    ProgressView("カタログを取得中")
                    Spacer()
                } else if filtered.isEmpty {
                    Spacer()
                    Image(systemName: "tray")
                        .font(.largeTitle)
                        .foregroundColor(.secondary)
                    Text("アプリがありません")
                        .foregroundColor(.secondary)
                        .padding(.top, 8)
                    Spacer()
                } else {
                    List(filtered) { app in
                        NavigationLink {
                            AppDetailView(app: app, vm: vm)
                        } label: {
                            AppRow(app: app, isFavorite: vm.favorites.contains(app.id))
                        }
                        .listRowSeparatorTint(Color.primary.opacity(0.15))
                    }
                    .listStyle(.plain)
                }

                if let error = vm.errorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .padding(8)
                }
            }
            .navigationTitle("IPA Store")
            .searchable(text: $search, prompt: "検索（YouTubeなど）")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        showSources = true
                    } label: {
                        Image(systemName: "list.bullet.rectangle")
                    }
                    .accessibilityLabel("ソース")
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showAdd = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("追加")
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        Task { await vm.refresh() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("更新")
                }
            }
            .sheet(isPresented: $showSources) {
                SourcesView(vm: vm)
            }
            .sheet(isPresented: $showAdd) {
                AddView(vm: vm)
            }
            .task {
                if vm.apps.isEmpty { await vm.refresh() }
            }
            .refreshable {
                await vm.refresh()
            }
        }
        .tint(.primary)
    }
}

struct AppRow: View {
    let app: StoreApp
    let isFavorite: Bool

    var body: some View {
        HStack(spacing: 12) {
            AsyncImage(url: URL(string: app.iconURL)) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFit()
                default:
                    Image(systemName: "app.dashed")
                        .font(.title2)
                        .foregroundColor(.secondary)
                }
            }
            .frame(width: 48, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.15), lineWidth: 1))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(app.name).font(.headline).lineLimit(1)
                    if isFavorite {
                        Image(systemName: "heart.fill").font(.caption)
                    }
                }
                if !app.subtitle.isEmpty {
                    Text(app.subtitle).font(.subheadline).foregroundColor(.secondary).lineLimit(1)
                } else if !app.developer.isEmpty {
                    Text(app.developer).font(.subheadline).foregroundColor(.secondary).lineLimit(1)
                }
                Text("\(app.category) ・ \(app.sourceName)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Image(systemName: "arrow.down.circle")
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 4)
    }
}

struct AppDetailView: View {
    let app: StoreApp
    @ObservedObject var vm: StoreViewModel
    @State private var downloading = false
    @State private var progressText = ""
    @State private var downloadedURL: URL?
    @State private var showShare = false
    @State private var copied = false
    @State private var errorText: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 16) {
                    AsyncImage(url: URL(string: app.iconURL)) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFit()
                        default:
                            Image(systemName: "app.dashed").font(.largeTitle).foregroundColor(.secondary)
                        }
                    }
                    .frame(width: 84, height: 84)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.primary.opacity(0.15), lineWidth: 1))

                    VStack(alignment: .leading, spacing: 5) {
                        Text(app.name).font(.title2.bold())
                        if !app.developer.isEmpty {
                            Text(app.developer).foregroundColor(.secondary)
                        }
                        Text(app.category + " ・ " + app.sourceName)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Button {
                        vm.toggleFavorite(app)
                    } label: {
                        Image(systemName: vm.favorites.contains(app.id) ? "heart.fill" : "heart")
                            .font(.title3)
                    }
                }

                HStack(spacing: 0) {
                    infoCell(title: "バージョン", value: app.version.isEmpty ? "不明" : app.version)
                    Divider().frame(height: 36)
                    infoCell(title: "サイズ", value: app.sizeText)
                    Divider().frame(height: 36)
                    infoCell(title: "更新日", value: app.dateText)
                }
                .padding(.vertical, 10)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.2), lineWidth: 1))

                Button {
                    Task { await download() }
                } label: {
                    HStack {
                        if downloading {
                            ProgressView().tint(Color(UIColor.systemBackground))
                        } else {
                            Image(systemName: "arrow.down.to.line")
                        }
                        Text(downloading ? (progressText.isEmpty ? "ダウンロード中" : progressText) : ".ipaをダウンロード")
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Color.primary)
                    .foregroundColor(Color(UIColor.systemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .disabled(downloading)

                if downloadedURL != nil {
                    Button {
                        showShare = true
                    } label: {
                        Label("ファイルに保存 / 共有", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.4), lineWidth: 1))
                    }
                    Text("保存先: このアプリのDocumentsフォルダ。ファイルアプリからも開けます。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Button {
                    UIPasteboard.general.string = app.downloadURL
                    copied = true
                } label: {
                    Label(copied ? "コピーしました" : "ダウンロードURLをコピー", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.4), lineWidth: 1))
                }

                if let errorText {
                    Text(errorText).font(.subheadline).foregroundColor(.secondary)
                }

                if !app.description.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("説明").font(.headline)
                        Text(app.description).font(.body)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Bundle ID").font(.caption).foregroundColor(.secondary)
                    Text(app.bundleID).font(.footnote).textSelection(.enabled)
                    Text("ダウンロードURL").font(.caption).foregroundColor(.secondary).padding(.top, 6)
                    Text(app.downloadURL).font(.footnote).textSelection(.enabled)
                }

                if app.isCustom {
                    Button(role: .destructive) {
                        vm.deleteCustomApp(app)
                    } label: {
                        Label("このカスタムIPAを削除", systemImage: "trash")
                    }
                }
            }
            .padding()
        }
        .navigationTitle(app.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showShare) {
            if let downloadedURL {
                ShareSheet(items: [downloadedURL])
            }
        }
    }

    private func infoCell(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(title).font(.caption).foregroundColor(.secondary)
            Text(value).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }

    private func download() async {
        guard let url = URL(string: app.downloadURL) else {
            errorText = "ダウンロードURLが不正です"
            return
        }
        downloading = true
        errorText = nil
        progressText = "ダウンロード中"
        defer { downloading = false }
        do {
            let (tempURL, response) = try await URLSession.shared.download(from: url)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                errorText = "ダウンロード失敗: HTTP \(http.statusCode)"
                return
            }
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            var fileName = url.lastPathComponent
            if !fileName.lowercased().hasSuffix(".ipa") {
                fileName = app.name.replacingOccurrences(of: "/", with: "-") + ".ipa"
            }
            let dest = docs.appendingPathComponent(fileName)
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.moveItem(at: tempURL, to: dest)
            downloadedURL = dest
            progressText = ""
            showShare = true
        } catch {
            errorText = "ダウンロード失敗: \(error.localizedDescription)"
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

struct SourcesView: View {
    @ObservedObject var vm: StoreViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var url = ""

    var body: some View {
        NavigationStack {
            List {
                Section("標準ソース") {
                    ForEach(vm.sources.filter { $0.isStandard }) { source in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(source.name).font(.headline)
                            Text(source.url).font(.caption).foregroundColor(.secondary).lineLimit(1)
                        }
                    }
                }
                Section("カスタムソース") {
                    ForEach(vm.sources.filter { !$0.isStandard }) { source in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(source.name).font(.headline)
                            Text(source.url).font(.caption).foregroundColor(.secondary).lineLimit(1)
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                vm.deleteSource(source)
                            } label: {
                                Label("削除", systemImage: "trash")
                            }
                        }
                    }
                    TextField("名前（任意）", text: $name)
                    TextField("AltStoreソースURL", text: $url)
                        .keyboardType(.URL)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    Button {
                        vm.addSource(name: name, url: url)
                        name = ""
                        url = ""
                    } label: {
                        Label("ソースを追加", systemImage: "plus.circle")
                    }
                    .disabled(url.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .navigationTitle("ソース")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
        }
    }
}

struct AddView: View {
    @ObservedObject var vm: StoreViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var url = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("自分のIPAを追加") {
                    TextField("名前", text: $name)
                    TextField(".ipaのURL", text: $url)
                        .keyboardType(.URL)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                }
                Section {
                    Button {
                        vm.addCustomApp(name: name, url: url)
                        dismiss()
                    } label: {
                        Label("追加", systemImage: "plus.circle")
                    }
                    .disabled(url.trimmingCharacters(in: .whitespaces).isEmpty)
                } footer: {
                    Text("追加したIPAは「カスタム」カテゴリに表示されます。")
                }
            }
            .navigationTitle("IPAを追加")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
            }
        }
    }
}
