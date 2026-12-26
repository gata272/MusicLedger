import SwiftUI
import UniformTypeIdentifiers

/// 全曲制覇率の単体画面。
/// ガラスは標準部品（ツールバー・セグメンテッド・主ボタン）に任せ、
/// 本文と一覧は紙色の静かな面に置く（ui-direction.md 準拠）。
struct DiscographyView: View {
    @EnvironmentObject private var store: StatsStore
    var goToData: () -> Void = {}
    @AppStorage("ui.discographyArtist")
    private var selectedArtist = DiscographyView.favoriteArtists[0]
    @State private var customArtist = ""
    @State private var catalog: [CatalogTrack] = []
    @State private var catalogArtist = ""
    @State private var catalogMessage: String? = nil
    @State private var isFetchingCatalog = false
    @AppStorage("ui.discographyListMode") private var listMode: ListMode = .unplayed
    @State private var shareItem: ShareItem? = nil
    /// 一覧の制覇率バー用に、保存済みカタログをまとめて保持する。
    @State private var cachedCatalogs: [String: [CatalogTrack]] = [:]
    @AppStorage("discography.sortMode") private var sortMode: SortMode = .title

    enum ListMode: String, CaseIterable {
        case unplayed = "未聴"
        case played = "聴いた"
    }

    enum SortMode: String, CaseIterable {
        case title = "曲名順"
        case album = "アルバム順"
        case year = "発売年順"
    }

    static let favoriteArtists = [
        "9Lana", "Ado", "back number", "DECO*27", "Kanaria", "King Gnu",
        "大森元貴", "Mrs. GREEN APPLE", "なとり", "siip", "RADWIMPS",
        "Official髭男dism", "nqrse", "SEKAI NO OWARI", "syudou", "Vaundy",
        "ずっと真夜中でいいのに。", "ヨルシカ", "ロクデナシ", "内緒のピアス", "米津玄師",
    ]

    private var artist: String {
        customArtist.isEmpty ? selectedArtist : customArtist
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.spaceL) {
                    if let aggregate = store.aggregate {
                        summarySection(aggregate)
                        artistSection(aggregate, proxy: proxy)
                        discographySection(aggregate)
                            .id("discographyDetail")
                    } else {
                        emptySection
                    }
                    Text("カタログ取得のときだけ、アーティスト名をApple（iTunes Search API）へ送ります。"
                         + "制覇率はApple Music（日本）のカタログ基準で、Spotifyとはずれることがあります。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(Theme.spaceM)
            }
            }
            .background(Theme.pageBackground)
            .navigationTitle("全曲制覇率")
            .sheet(item: $shareItem) { item in
                ShareSheet(items: [item.url])
            }
            .onAppear {
                cachedCatalogs = CatalogCache.loadAll()
                loadCachedCatalog()
            }
        }
    }

    private var emptySection: some View {
        EmptyStateView(
            systemImage: "checkmark.circle",
            title: "好きなアーティストの全曲のうち、\n何曲聴いたかを確かめます",
            message: "履歴を読み込むと、聴いた曲がアーティストごとに並びます。",
            actionTitle: "データタブで履歴を読み込む",
            action: goToData)
    }

    private func summarySection(_ aggregate: ListeningAggregate) -> some View {
        VStack(alignment: .leading, spacing: Theme.spaceS) {
            SectionLabel(title: "履歴の概要")
            Card {
                VStack(spacing: Theme.spaceS) {
                    InfoRow(label: "総再生回数", value: "\(Format.count(aggregate.totalPlays))回")
                    Divider().overlay(Theme.line)
                    InfoRow(label: "曲の種類", value: "\(Format.count(aggregate.tracks.count))曲")
                    Divider().overlay(Theme.line)
                    InfoRow(label: "期間",
                            value: "\(Format.japaneseDay(aggregate.firstDay)) 〜 \(Format.japaneseDay(aggregate.lastDay))")
                }
            }
        }
    }

    /// 21組それぞれ、履歴の中で聴いた曲数。カタログ取得済みなら制覇率も出す。
    /// 一覧のバーは無彩色（朱色は詳細の大きなバーだけ）。タップで下の詳細に切り替わる。
    private func artistSection(_ aggregate: ListeningAggregate,
                               proxy: ScrollViewProxy) -> some View {
        CollapsibleSection(title: "追っているアーティスト", detail: "聴いた曲数") {
            Card {
                VStack(spacing: 0) {
                    ForEach(Self.favoriteArtists, id: \.self) { name in
                        let played = playedTitles(aggregate, artist: name)
                        let cached = cachedCatalogs[name] ?? []
                        let ratio: Double? = cached.isEmpty ? nil
                            : Double(cached.filter {
                                played.contains(CatalogClient.normalize($0.title))
                              }.count) / Double(cached.count)
                        Button {
                            selectedArtist = name
                            customArtist = ""
                            loadCachedCatalog()
                            withAnimation(Theme.spring) {
                                proxy.scrollTo("discographyDetail", anchor: .top)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: Theme.spaceS) {
                                HStack(spacing: Theme.spaceS) {
                                    Text(name)
                                        .font(.subheadline)
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    if name == artist {
                                        Image(systemName: "checkmark")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(Theme.accent)
                                            .accessibilityHidden(true)
                                    }
                                    Spacer(minLength: Theme.spaceM)
                                    if let ratio {
                                        Text(Format.percent(ratio))
                                            .font(.subheadline)
                                            .foregroundStyle(ratio >= 1
                                                             ? Theme.complete : Color.secondary)
                                            .monospacedDigit()
                                    }
                                    Text("\(Format.count(played.count))曲")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                                if let ratio {
                                    CompletionBar(
                                        ratio: ratio,
                                        color: ratio >= 1 ? Theme.complete
                                                          : Theme.barNeutral)
                                }
                            }
                            .padding(.horizontal, Theme.spaceS)
                            .padding(.vertical, 6)
                            .frame(minHeight: 44)
                            .background(name == artist ? Theme.accentSoft : Color.clear,
                                        in: RoundedRectangle(cornerRadius: Theme.radiusControl,
                                                             style: .continuous))
                            .contentShape(Rectangle())
                        }
                        .pressable()
                        .accessibilityLabel(ratio.map {
                            "\(name)、\(played.count)曲、制覇率\(Format.percent($0))"
                        } ?? "\(name)、\(played.count)曲")
                    }
                }
            }
        }
    }

    private func discographySection(_ aggregate: ListeningAggregate) -> some View {
        let played = playedTitles(aggregate, artist: artist)
        let catalogForArtist = catalogArtist == artist ? catalog : []
        let unplayed = catalogForArtist.filter {
            !played.contains(CatalogClient.normalize($0.title))
        }
        let playedCatalog = catalogForArtist.filter {
            played.contains(CatalogClient.normalize($0.title))
        }
        let shown = sorted(listMode == .unplayed ? unplayed : playedCatalog)
        return VStack(alignment: .leading, spacing: Theme.spaceS) {
            SectionLabel(title: "全曲制覇率", detail: "iTunesカタログ基準・最大200曲")
            HStack(spacing: Theme.spaceS) {
                Picker("アーティスト", selection: $selectedArtist) {
                    ForEach(Self.favoriteArtists, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.menu)
                .tint(Theme.accent)
                .onChange(of: selectedArtist) { _, _ in
                    customArtist = ""
                    loadCachedCatalog()
                }
                TextField("別のアーティスト名", text: $customArtist)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .accessibilityLabel("アーティスト名を入力")
                    .onSubmit { loadCachedCatalog() }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(Theme.cardBackground,
                                in: RoundedRectangle(cornerRadius: Theme.radiusControl,
                                                     style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.radiusControl,
                                         style: .continuous)
                            .strokeBorder(Theme.line, lineWidth: 1))
            }
            Button {
                fetchCatalog(artist: artist)
            } label: {
                if isFetchingCatalog {
                    HStack(spacing: Theme.spaceS) {
                        ProgressView()
                        Text("カタログを取得しています")
                    }
                    .padding(.horizontal, Theme.spaceS)
                    .frame(minHeight: 44)
                } else {
                    Label("\(artist) のカタログを取得", systemImage: "music.note.list")
                        .padding(.horizontal, Theme.spaceS)
                        .frame(minHeight: 44)
                }
            }
            .primaryButton()
            .disabled(isFetchingCatalog)

            if let catalogMessage {
                Text(catalogMessage).font(.caption).foregroundStyle(.secondary)
            } else if catalogForArtist.isEmpty {
                Text("カタログを取得すると、制覇率と未聴曲が並びます。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !catalogForArtist.isEmpty {
                Card {
                    // 朱色はこの大きなバーだけ。100%では深緑に変わる。
                    let ratio = Double(playedCatalog.count)
                        / Double(max(catalogForArtist.count, 1))
                    VStack(alignment: .leading, spacing: Theme.spaceS) {
                        HStack(alignment: .firstTextBaseline, spacing: Theme.spaceM) {
                            Text(Format.percent(ratio))
                                .font(.largeTitle.weight(.semibold))
                                .foregroundStyle(ratio >= 1 ? Theme.complete : Color.primary)
                                .monospacedDigit()
                            VStack(alignment: .leading, spacing: 1) {
                                Text("\(Format.count(playedCatalog.count)) / "
                                     + "\(Format.count(catalogForArtist.count))曲を聴取済み")
                                    .font(.subheadline).foregroundStyle(.secondary)
                                    .monospacedDigit()
                                if !unplayed.isEmpty {
                                    Text("あと\(Format.count(unplayed.count))曲")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Theme.accent)
                                        .monospacedDigit()
                                }
                            }
                        }
                        CompletionBar(ratio: ratio,
                                      color: ratio >= 1 ? Theme.complete : Theme.accent,
                                      height: 8)

                        Picker("表示", selection: $listMode) {
                            ForEach(ListMode.allCases, id: \.self) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .padding(.top, Theme.spaceS)

                        HStack {
                            Spacer()
                            Menu {
                                Picker("並び順", selection: $sortMode) {
                                    ForEach(SortMode.allCases, id: \.self) { mode in
                                        Text(mode.rawValue).tag(mode)
                                    }
                                }
                            } label: {
                                Label("並び: \(sortMode.rawValue)",
                                      systemImage: "arrow.up.arrow.down")
                                    .font(.subheadline)
                                    .frame(minHeight: 44)
                            }
                            .tint(.secondary)
                        }

                        if shown.isEmpty {
                            Text(listMode == .unplayed
                                 ? "未聴の曲はありません。全曲制覇です。"
                                 : "カタログの曲と履歴が一致していません。"
                                   + "アーティスト名の表記を確かめてください。")
                                .font(.subheadline).foregroundStyle(.secondary)
                        } else {
                            ForEach(Array(shown.prefix(50).enumerated()),
                                    id: \.element.id) { index, track in
                                if index > 0 { Divider().overlay(Theme.line) }
                                HStack(alignment: .firstTextBaseline,
                                       spacing: Theme.spaceM) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(track.title)
                                            .font(.subheadline).lineLimit(1)
                                        if !track.collection.isEmpty {
                                            Text(track.collection)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer(minLength: Theme.spaceM)
                                    if let year = track.releaseYear {
                                        Text("\(year)年")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .monospacedDigit()
                                    }
                                }
                            }
                            if shown.count > 50 {
                                Text("ほか \(Format.count(shown.count - 50))曲")
                                    .font(.caption).foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }

                        if !unplayed.isEmpty {
                            Button {
                                shareUnplayed(artist: artist,
                                              tracks: sorted(unplayed))
                            } label: {
                                Label("未聴曲リストを書き出す",
                                      systemImage: "square.and.arrow.up")
                                    .frame(minHeight: 44)
                            }
                            .buttonStyle(.bordered)
                            .tint(Theme.accent)
                            .padding(.top, Theme.spaceS)
                        }
                    }
                }
            }
        }
    }

    /// 表示と書き出しで共通の並び替え。発売年が無い曲は最後に回す。
    private func sorted(_ tracks: [CatalogTrack]) -> [CatalogTrack] {
        switch sortMode {
        case .title:
            return tracks.sorted {
                $0.title.localizedStandardCompare($1.title) == .orderedAscending
            }
        case .album:
            return tracks.sorted {
                let a = $0.collection.isEmpty ? "\u{10FFFF}" : $0.collection
                let b = $1.collection.isEmpty ? "\u{10FFFF}" : $1.collection
                if a != b {
                    return a.localizedStandardCompare(b) == .orderedAscending
                }
                return $0.title.localizedStandardCompare($1.title) == .orderedAscending
            }
        case .year:
            return tracks.sorted {
                let a = $0.releaseYear ?? Int.max
                let b = $1.releaseYear ?? Int.max
                if a != b { return a < b }
                return $0.title.localizedStandardCompare($1.title) == .orderedAscending
            }
        }
    }

    /// 履歴の中でそのアーティストとして聴いた曲名（正規化済み）の集合。
    private func playedTitles(_ aggregate: ListeningAggregate, artist: String) -> Set<String> {
        Set(aggregate.tracks.values
            .filter { CatalogClient.artistMatches($0.artist, target: artist) }
            .map { CatalogClient.normalize($0.title) })
    }

    private func loadCachedCatalog() {
        if let cached = CatalogCache.load(artist: artist), !cached.isEmpty {
            catalog = cached
            catalogArtist = artist
            catalogMessage = "保存済みのカタログを表示しています。再取得すると最新になります。"
        } else {
            catalog = []
            catalogArtist = ""
            catalogMessage = nil
        }
    }

    private func fetchCatalog(artist: String) {
        isFetchingCatalog = true
        catalogMessage = nil
        Task {
            do {
                let tracks = try await CatalogClient.fetchSongs(artist: artist)
                catalog = tracks
                catalogArtist = artist
                if tracks.isEmpty {
                    catalogMessage = "カタログが見つかりませんでした。名前の表記を変えてみてください。"
                } else {
                    CatalogCache.save(artist: artist, tracks: tracks)
                    cachedCatalogs[artist] = tracks
                    if tracks.count >= 200 {
                        catalogMessage = "200曲の上限に達しています。全曲ではない可能性があります。"
                    }
                }
            } catch {
                catalogMessage = "取得に失敗しました（\(error.localizedDescription)）。"
                    + "通信を確認して、もう一度取得してください。"
            }
            isFetchingCatalog = false
        }
    }

    private func shareUnplayed(artist: String, tracks: [CatalogTrack]) {
        let lines = tracks.map { track in
            track.collection.isEmpty
                ? track.title
                : "\(track.title)\t\(track.collection)"
        }
        let text = "\(artist) 未聴曲リスト（\(tracks.count)曲）\n"
            + lines.joined(separator: "\n") + "\n"
        if let url = DocStore.tempFile(name: "\(artist)-未聴曲.txt",
                                       data: Data(text.utf8)) {
            shareItem = ShareItem(url: url)
        }
    }
}
