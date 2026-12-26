import SwiftUI
import UniformTypeIdentifiers

/// Spotify統計のルート。履歴の読み込み口は「データ」タブ1つだけ。
/// 読み込み状態（件数・期間・いつ読んだか）はデータタブの最上部と、
/// 各タブの空状態から常に見える。普段使う操作を奥に隠さない。
struct RootView: View {
    @StateObject private var store = StatsStore()
    @StateObject private var model = AppModel()
    /// 前回開いていたタブを覚える
    @AppStorage("ui.mainTab") private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            StatsTabView(goToData: { tab = 3 })
                .tabItem { Label("統計", systemImage: "chart.bar") }
                .tag(0)
            ArchaeologyView(goToData: { tab = 3 })
                .tabItem { Label("考古学", systemImage: "clock.arrow.circlepath") }
                .tag(1)
            DiscographyView(goToData: { tab = 3 })
                .tabItem { Label("制覇率", systemImage: "checkmark.circle") }
                .tag(2)
            DataView()
                .tabItem { Label("データ", systemImage: "square.and.arrow.down") }
                .tag(3)
        }
        .tint(Theme.accent)
        .environmentObject(store)
        .environmentObject(model)
        .onAppear { store.loadSaved() }
        .onChange(of: store.entries.count) { _, _ in
            if !model.periodInitialized, let mn = store.dataMin, let mx = store.dataMax {
                model.from = mn
                model.to = mx
                model.preset = "all"
                model.periodInitialized = true
            }
        }
    }
}

/// 統計タブ。ホーム／ランキング／グラフ／アーティストを
/// セグメンテッドで切り替える（統計の期間・条件はAppModelで共有）。
struct StatsTabView: View {
    @EnvironmentObject private var store: StatsStore
    @EnvironmentObject private var model: AppModel
    var goToData: () -> Void = {}
    /// 前回開いていた統計セクションを覚える
    @AppStorage("ui.statsSection") private var savedSection = 0

    var body: some View {
        VStack(spacing: 0) {
            Picker("統計の表示", selection: $model.tab) {
                Text("ホーム").tag(0)
                Text("ランキング").tag(1)
                Text("グラフ").tag(2)
                Text("アーティスト").tag(3)
            }
            .pickerStyle(.segmented)
            .floatingGlassBar()
            .padding(.horizontal, Theme.spaceM)
            .padding(.vertical, Theme.spaceS)

            if store.entries.isEmpty {
                emptyState
            } else {
                switch model.tab {
                case 1: RankingView()
                case 2: ChartsView()
                case 3: ArtistView()
                default: HomeView()
                }
            }
        }
        .background(Theme.pageBackground)
        .onAppear { model.tab = savedSection }
        .onChange(of: model.tab) { _, newValue in savedSection = newValue }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: Theme.spaceM) {
            if store.isBusy {
                LoadingRow(text: store.progressText.isEmpty
                           ? "履歴を読み込んでいます" : store.progressText)
            } else {
                EmptyStateView(
                    systemImage: "chart.bar",
                    title: "再生履歴を読み込むと、\n期間ごとの統計が並びます",
                    message: "統計・考古学・制覇率で同じ履歴を共有します。",
                    actionTitle: "データタブで履歴を読み込む",
                    action: goToData)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.spaceM)
    }
}

/// データタブ。読み込み・状態表示・バックアップ・削除をここに集約する。
struct DataView: View {
    @EnvironmentObject private var store: StatsStore
    @EnvironmentObject private var model: AppModel
    @State private var showDeleteConfirm = false
    @State private var backupItem: BackupFileItem? = nil
    @State private var showRestorePicker = false

    private struct BackupFileItem: Identifiable {
        let id = UUID()
        let url: URL
    }

    var body: some View {
        NavigationStack {
            List {
                statusSection
                importSection
                backupSection
                aboutSection
            }
            .scrollContentBackground(.hidden)
            .background(Theme.pageBackground)
            .navigationTitle("データ")
            .alert("履歴をすべて削除しますか？", isPresented: $showDeleteConfirm) {
                Button("履歴を削除", role: .destructive) {
                    store.deleteAllData()
                    model.artist = ""
                    model.periodInitialized = false
                }
                Button("やめる", role: .cancel) {}
            } message: {
                Text("読み込んだ再生履歴がすべて消えます。再度ZIPを読み込めば復元できます。")
            }
            .sheet(item: $backupItem) { item in
                ActivityView(items: [item.url])
            }
            .sheet(isPresented: $showRestorePicker) {
                DocumentPicker(types: [.json], allowsMultiple: false) { urls in
                    showRestorePicker = false
                    if let url = urls.first {
                        store.restoreBackup(url)
                    }
                }
            }
        }
    }

    /// 読み込み状態。いつ・何件・どの期間かを最初に見せる。
    private var statusSection: some View {
        Section("読み込み状態") {
            if store.entries.isEmpty {
                Text(store.isBusy ? "読み込み中です" : "まだ履歴を読み込んでいません")
                    .foregroundStyle(.secondary)
            } else {
                LabeledContent("再生履歴", value: "\(Fmt.num(store.entries.count)) 件")
                    .monospacedDigit()
                if let mn = store.dataMin, let mx = store.dataMax {
                    LabeledContent("履歴の期間",
                                   value: "\(Fmt.date(mn)) 〜 \(Fmt.date(mx))")
                }
                if let at = store.importedAt {
                    LabeledContent("最後に読み込んだ日", value: Fmt.date(at))
                }
                if let bytes = store.savedDataBytes {
                    LabeledContent("保存サイズ",
                                   value: ByteCountFormatter.string(
                                       fromByteCount: Int64(bytes), countStyle: .file))
                }
            }
            if store.isBusy {
                LoadingRow(text: store.progressText.isEmpty
                           ? "処理しています" : store.progressText)
            }
            if !store.statusText.isEmpty {
                Text(store.statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var importSection: some View {
        Section("履歴を読み込む") {
            ImportButton(title: store.entries.isEmpty
                         ? "履歴ZIP / JSONを選ぶ" : "追加で読み込む")
                .frame(minHeight: 44)
            Text("Spotifyの「拡張ストリーミング履歴」のZIPをそのまま選んでください。"
                 + "読み直しても重複は除かれ、不足している情報だけが補われます。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var backupSection: some View {
        Section("バックアップ") {
            Button {
                if let url = store.makeBackupFile() {
                    backupItem = BackupFileItem(url: url)
                }
            } label: {
                Label("バックアップを書き出す", systemImage: "square.and.arrow.up")
            }
            .disabled(store.entries.isEmpty || store.isBusy)
            .frame(minHeight: 44)
            Button {
                showRestorePicker = true
            } label: {
                Label("バックアップから復元", systemImage: "square.and.arrow.down")
            }
            .disabled(store.isBusy)
            .frame(minHeight: 44)
            Button("履歴をすべて削除", role: .destructive) {
                showDeleteConfirm = true
            }
            .disabled(store.entries.isEmpty || store.isBusy)
            .frame(minHeight: 44)
        }
    }

    private var aboutSection: some View {
        Section("データの扱い") {
            Text("読み込んだ履歴はこのアプリの中だけに保存され、外部に送信されることはありません。"
                 + "制覇率のカタログ取得のときだけ、アーティスト名をApple（iTunes Search API）へ送ります。")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("ZIPの入手方法: Spotifyの「アカウント」→「プライバシー設定」→"
                 + "「データをダウンロードする」で「拡張ストリーミング履歴」をリクエストし、"
                 + "数日後に届くメールからダウンロードします。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
