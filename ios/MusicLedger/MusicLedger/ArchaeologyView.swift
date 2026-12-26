import SwiftUI

// MARK: - 画面

struct ArchaeologyView: View {
    @EnvironmentObject private var store: StatsStore
    var goToData: () -> Void = {}
    @State private var selectedDate = Date()
    @State private var entertainment: EntertainmentData? = nil
    @State private var dayPlays: [DayPlay] = []
    @State private var daySummaryText: String? = nil
    @State private var showAllPlays = false
    @State private var drewRandomDay = false

    private struct DayPlay: Identifiable {
        var id: Int
        var time: String
        var title: String
        var artist: String
        var ms: Int
        var skipped: Bool
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.spaceL) {
                    if let aggregate = store.aggregate {
                        todayDigSection(aggregate)
                        summarySection(aggregate)
                        archaeologySection(aggregate)
                        eraSection
                        monthlySection(aggregate)
                        buriedSection(aggregate)
                        comebackSection
                        skipSection
                        anniversarySection
                    } else {
                        emptySection
                    }
                }
                .padding(Theme.spaceM)
            }
            .background(Theme.pageBackground)
            .navigationTitle("聴取考古学")
        }
        .task(id: "\(store.entries.count)-\(store.aggregate?.totalPlays ?? 0)") {
            let entries = store.entries
            let aggregate = store.aggregate
            guard !entries.isEmpty else { entertainment = nil; return }
            entertainment = await Task.detached(priority: .userInitiated) {
                EntertainmentBuilder.build(entries: entries, aggregate: aggregate)
            }.value
        }
        .onAppear { refreshDayPlays() }
        .onChange(of: selectedDate) { _, _ in refreshDayPlays() }
        .onChange(of: store.entries.count) { _, _ in refreshDayPlays() }
    }

    private var emptySection: some View {
        EmptyStateView(
            systemImage: "clock.arrow.circlepath",
            title: "Spotifyの再生履歴から、\nあの日何を聴いていたかを掘り起こします",
            message: "履歴を読み込むと、ここに掘り起こしが並びます。",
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
                    InfoRow(label: "総再生時間",
                            value: "\(Format.count(aggregate.totalMs / 3_600_000))時間\((aggregate.totalMs / 60_000) % 60)分")
                    Divider().overlay(Theme.line)
                    InfoRow(label: "曲の種類", value: "\(Format.count(aggregate.tracks.count))曲")
                    Divider().overlay(Theme.line)
                    InfoRow(label: "期間",
                            value: "\(Format.japaneseDay(aggregate.firstDay)) 〜 \(Format.japaneseDay(aggregate.lastDay))")
                }
            }
        }
    }

    // MARK: - あの日 / ランダムな1日（分単位タイムライン）

    private func archaeologySection(_ aggregate: ListeningAggregate) -> some View {
        VStack(alignment: .leading, spacing: Theme.spaceS) {
            SectionLabel(title: "あの日、何を聴いていたか")
            Button {
                drawRandomDay()
            } label: {
                Label(drewRandomDay ? "別の日を引く" : "ランダムな1日を引く",
                      systemImage: "shuffle")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .primaryButton()
            .disabled(entertainment?.recordedDays.isEmpty ?? true)
            HStack(spacing: Theme.spaceS) {
                dayStepButton(systemImage: "chevron.left", label: "前日", days: -1)
                DatePicker("日付", selection: $selectedDate, displayedComponents: .date)
                    .labelsHidden()
                    .frame(minHeight: 44)
                dayStepButton(systemImage: "chevron.right", label: "翌日", days: 1)
                Spacer()
                Button("1年前の今日") {
                    if let date = Calendar.current.date(byAdding: .year, value: -1, to: Date()) {
                        drewRandomDay = false
                        selectedDate = date
                    }
                }
                .buttonStyle(.bordered)
                .tint(Theme.accent)
                .frame(minHeight: 44)
            }
            Card {
                if dayPlays.isEmpty {
                    Text("この日の再生記録はありません。「ランダムな1日を引く」で記録のある日へ移れます。")
                        .font(.subheadline).foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: Theme.spaceS) {
                        Text(Format.japaneseDay(Format.dayKey.string(from: selectedDate)))
                            .font(.headline)
                        if let daySummaryText {
                            Text(daySummaryText)
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        ForEach(visibleDayPlays) { play in
                            HStack(alignment: .firstTextBaseline, spacing: Theme.spaceS) {
                                Text(play.time)
                                    .font(.subheadline).foregroundStyle(.secondary)
                                    .monospacedDigit()
                                    .frame(width: 48, alignment: .leading)
                                RoundedRectangle(cornerRadius: 1, style: .continuous)
                                    .fill(play.skipped ? Theme.accent : Theme.lineStrong)
                                    .frame(width: 2, height: 34)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 1) {
                                    HStack(spacing: Theme.spaceS) {
                                        Text(play.title).font(.subheadline).lineLimit(1)
                                        if play.skipped {
                                            Text("スキップ")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(Theme.accent)
                                        }
                                    }
                                    Text(play.artist)
                                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                Text(durationLabel(play.ms))
                                    .font(.caption).foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                        if !showAllPlays && dayPlays.count > 100 {
                            MoreButton(remaining: dayPlays.count - 100) {
                                showAllPlays = true
                            }
                        }
                    }
                }
            }
        }
    }

    /// 前日／翌日へ1タップで移る小さなボタン
    private func dayStepButton(systemImage: String, label: String, days: Int) -> some View {
        Button {
            if let date = Calendar.current.date(byAdding: .day, value: days,
                                                to: selectedDate) {
                drewRandomDay = false
                selectedDate = date
            }
        } label: {
            Image(systemName: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 44, height: 44)
                .background(Theme.cardBackground, in: Circle())
                .overlay(Circle().strokeBorder(Theme.line, lineWidth: 1))
                .contentShape(Circle())
        }
        .pressable()
        .accessibilityLabel(label)
    }

    private var visibleDayPlays: [DayPlay] {
        showAllPlays ? dayPlays : Array(dayPlays.prefix(100))
    }

    private func drawRandomDay() {
        guard let days = entertainment?.recordedDays, let ord = days.randomElement()
        else { return }
        let parts = AggregateBuilder.dayString(ordinal: ord)
            .split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return }
        var components = DateComponents()
        components.year = parts[0]
        components.month = parts[1]
        components.day = parts[2]
        components.hour = 12
        guard let date = Calendar.current.date(from: components) else { return }
        drewRandomDay = true
        showAllPlays = false
        if Calendar.current.isDate(date, inSameDayAs: selectedDate) {
            refreshDayPlays()
        } else {
            selectedDate = date
        }
    }

    /// 選択日の再生を時刻順に取り出す（その日分だけ走査する）。
    private func refreshDayPlays() {
        showAllPlays = false
        let ord = DayCalc.ordinal(selectedDate)
        let calendar = Calendar.current
        var plays: [DayPlay] = []
        var totalMs = 0
        var msByArtist: [String: Int] = [:]
        var longest: PlayEntry? = nil
        for entry in store.entries where !entry.ep && entry.ord == ord {
            let minute = calendar.component(.minute, from: entry.date)
            plays.append(DayPlay(
                id: plays.count,
                time: String(format: "%02d:%02d", entry.hour, minute),
                title: entry.track, artist: entry.artist,
                ms: entry.ms, skipped: entry.sk == true))
            totalMs += entry.ms
            msByArtist[entry.artist, default: 0] += entry.ms
            if longest == nil || entry.ms > (longest?.ms ?? 0) { longest = entry }
        }
        dayPlays = plays
        if plays.isEmpty {
            daySummaryText = nil
        } else {
            var text = "\(Format.count(plays.count))件、合計\(durationLabel(totalMs))"
            if let top = msByArtist.max(by: { $0.value < $1.value }) {
                text += "。最も長く聴いたのは\(top.key)"
            }
            if let longest {
                text += "。その日の一曲は「\(longest.track)」"
            }
            daySummaryText = text
        }
    }

    private func durationLabel(_ ms: Int) -> String {
        let seconds = Int((Double(ms) / 1000).rounded())
        if seconds < 60 { return "\(seconds)秒" }
        return "\(seconds / 60)分\(String(format: "%02d", seconds % 60))秒"
    }

    private func buriedSection(_ aggregate: ListeningAggregate) -> some View {
        // 2年以上聴いていないのに、かつて10回以上聴いた曲
        let cutoff = Format.dayKey.string(
            from: Calendar.current.date(byAdding: .year, value: -2, to: Date()) ?? Date())
        let buried = aggregate.tracks.values
            .filter { $0.plays >= 10 && !$0.lastPlayed.isEmpty && $0.lastPlayed < cutoff }
            .sorted { $0.plays > $1.plays }
            .prefix(10)
        return CollapsibleSection(title: "埋もれた名曲", detail: "2年以上ご無沙汰") {
            Card {
                if buried.isEmpty {
                    Text("10回以上聴いて2年以上ご無沙汰の曲はありません。")
                        .font(.subheadline).foregroundStyle(.secondary)
                } else {
                    VStack(spacing: Theme.spaceS) {
                        ForEach(Array(buried), id: \.key) { stat in
                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(stat.title).font(.subheadline).lineLimit(1)
                                    Text("\(stat.artist)（最後は\(Format.japaneseDay(stat.lastPlayed))）")
                                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                Text("\(Format.count(stat.plays))回")
                                    .font(.subheadline).foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 時代区分

    private static let eraColors: [Color] = [
        Color(red: 0.780, green: 0.243, blue: 0.114),
        Color(red: 0.180, green: 0.369, blue: 0.306),
        Color(red: 0.541, green: 0.427, blue: 0.122),
        Color(red: 0.251, green: 0.314, blue: 0.420),
        Color(red: 0.478, green: 0.231, blue: 0.310),
        Color(red: 0.310, green: 0.420, blue: 0.180),
        Color(red: 0.420, green: 0.290, blue: 0.184),
        Color(red: 0.200, green: 0.333, blue: 0.369),
        Color(red: 0.549, green: 0.290, blue: 0.184),
        Color(red: 0.329, green: 0.282, blue: 0.420),
    ]

    private func eraColor(_ index: Int) -> Color {
        Self.eraColors[index % Self.eraColors.count]
    }

    @ViewBuilder
    private var eraSection: some View {
        VStack(alignment: .leading, spacing: Theme.spaceS) {
            SectionLabel(title: "時代区分", detail: "月ごとの最多アーティスト")
            Card {
                if let eras = entertainment?.eras, !eras.isEmpty {
                    VStack(alignment: .leading, spacing: Theme.spaceM) {
                        GeometryReader { geo in
                            HStack(spacing: 1) {
                                ForEach(eras) { era in
                                    Rectangle()
                                        .fill(eraColor(era.colorIndex))
                                        .frame(width: max(2, geo.size.width
                                            * CGFloat(era.months.count)
                                            / CGFloat(max(1, eras.reduce(0) { $0 + $1.months.count }))))
                                }
                            }
                        }
                        .frame(height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(spacing: Theme.spaceS) {
                            ForEach(eras) { era in
                                HStack(alignment: .firstTextBaseline, spacing: Theme.spaceS) {
                                    Circle()
                                        .fill(eraColor(era.colorIndex))
                                        .frame(width: 8, height: 8)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text("\(era.artist)の時代")
                                            .font(.subheadline.weight(.medium)).lineLimit(1)
                                        Text("\(EntertainmentBuilder.monthLabel(era.startMon)) 〜 \(EntertainmentBuilder.monthLabel(era.endMon))（\(era.months.count)か月）")
                                            .font(.caption).foregroundStyle(.secondary)
                                            .monospacedDigit()
                                    }
                                    Spacer()
                                    Text(hoursLabel(era.ms))
                                        .font(.subheadline).foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                            }
                        }
                    }
                } else {
                    if entertainment == nil {
                        LoadingRow(text: "時代を計算しています")
                    } else {
                        Text("時代を区切るには、もう少し長い期間の履歴が必要です。")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // MARK: - 離脱と復帰

    @ViewBuilder
    private var comebackSection: some View {
        CollapsibleSection(title: "離脱と復帰", detail: "半年以上の空白から") {
            Card {
                if let rows = entertainment?.comebacks, !rows.isEmpty {
                    VStack(spacing: Theme.spaceM) {
                        ForEach(Array(rows.prefix(10))) { row in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.artist)
                                    .font(.subheadline.weight(.medium)).lineLimit(1)
                                Text("\(EntertainmentBuilder.monthLabel(row.lastBeforeMon))まで聴いていて、\(row.gapMonths)か月の空白のあと\(EntertainmentBuilder.monthLabel(row.returnedMon))に復帰しました。空白前\(hoursLabel(row.beforeMs))、復帰後\(hoursLabel(row.afterMs))です。")
                                    .font(.caption).foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                } else {
                    if entertainment == nil {
                        LoadingRow(text: "復帰の記録を計算しています")
                    } else {
                        Text("半年以上の空白からの復帰は見つかりませんでした。")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // MARK: - スキップ法医学

    @ViewBuilder
    private var skipSection: some View {
        VStack(alignment: .leading, spacing: Theme.spaceS) {
            SectionLabel(title: "スキップ法医学", detail: "10回以上再生した曲")
            Card {
                if let data = entertainment {
                    VStack(alignment: .leading, spacing: Theme.spaceM) {
                        reasonEndSection(data)
                        if data.skipByRate.isEmpty {
                            Text("10回以上再生した曲がまだありません。")
                                .font(.subheadline).foregroundStyle(.secondary)
                        } else {
                            skipTable(title: "イントロで切られる曲",
                                      detail: "平均15秒以内、スキップ率30%以上",
                                      rows: Array(data.skipIntroCut.prefix(5)),
                                      accentFirst: false)
                            skipTable(title: "よく飛ばすのに、よく再生する曲",
                                      detail: "スキップ率35%以上",
                                      rows: Array(data.skipLoved.prefix(5)),
                                      accentFirst: false)
                            shuffleSkipSection(data)
                            skipTable(title: "スキップ率が高い曲",
                                      detail: nil,
                                      rows: Array(data.skipByRate.prefix(10)),
                                      accentFirst: true)
                            skipHabitText(data)
                        }
                    }
                } else {
                    LoadingRow(text: "スキップの癖を計算しています")
                }
            }
        }
    }

    private func skipTable(title: String, detail: String?,
                           rows: [SkipTrackRow], accentFirst: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.spaceS) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.spaceS) {
                Text(title).font(.subheadline.weight(.semibold))
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
            }
            if rows.isEmpty {
                Text("条件に合う曲はありませんでした。")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(Array(rows.enumerated()), id: \.element.key) { index, row in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(row.title).font(.subheadline).lineLimit(1)
                            Text(row.artist)
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(Format.percent(row.rate))
                                .font(.subheadline)
                                .foregroundStyle(accentFirst && index == 0
                                                 ? Theme.accent : Color.secondary)
                                .monospacedDigit()
                            Text(row.avgSkipSec.map {
                                "\(Format.count(row.plays))回中\(Format.count(row.skips))回、飛ばすまで平均\(Int($0.rounded()))秒"
                            } ?? "\(Format.count(row.plays))回中\(Format.count(row.skips))回")
                                .font(.caption2).foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                }
            }
        }
    }

    /// 旧保存データ（shuffle/reasonEndなし）向けの次の一手。
    /// 同じZIPを読み直すと、件数を増やさずに不足項目だけが補われる。
    private func reloadHint(_ what: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.spaceS) {
            Text("\(what)は、履歴を読み込み直すと表示されます。「データ」タブで同じZIPをもう一度読み込んでください。重複は数え直されず、不足している情報だけが補われます。")
                .font(.caption).foregroundStyle(.secondary)
            Button("データタブで履歴を読み込み直す") { goToData() }
                .buttonStyle(.bordered)
                .tint(Theme.accent)
                .frame(minHeight: 44)
        }
    }

    /// 終わり方の内訳（reason_endの分布）。棒は無彩色で、焦点は作らない。
    private func reasonEndSection(_ data: EntertainmentData) -> some View {
        VStack(alignment: .leading, spacing: Theme.spaceS) {
            Text("終わり方の内訳").font(.subheadline.weight(.semibold))
            if !data.hasReasonEndData {
                reloadHint("終わり方の内訳")
            } else {
                ForEach(Array(data.reasonEndRows.prefix(8))) { row in
                    HStack(alignment: .firstTextBaseline, spacing: Theme.spaceS) {
                        Text(row.label)
                            .font(.subheadline).lineLimit(1)
                            .frame(width: 112, alignment: .leading)
                        GeometryReader { geo in
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(Color.primary.opacity(0.16))
                                .frame(width: max(2, geo.size.width * CGFloat(row.share)),
                                       height: 8)
                                .frame(maxHeight: .infinity, alignment: .center)
                        }
                        .frame(height: 16)
                        Text("\(Format.count(row.count))件")
                            .font(.caption).foregroundStyle(.secondary)
                            .monospacedDigit()
                        Text(shareLabel(row.share))
                            .font(.caption).foregroundStyle(.secondary)
                            .monospacedDigit()
                            .frame(width: 48, alignment: .trailing)
                    }
                }
            }
        }
    }

    private func shareLabel(_ share: Double) -> String {
        String(format: "%.1f%%", share * 100)
    }

    /// シャッフルのときだけ飛ばされる曲。
    private func shuffleSkipSection(_ data: EntertainmentData) -> some View {
        VStack(alignment: .leading, spacing: Theme.spaceS) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.spaceS) {
                Text("シャッフルのときだけ飛ばされる曲")
                    .font(.subheadline.weight(.semibold))
                Text("シャッフル時 / 通常")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !data.hasShuffleData {
                reloadHint("シャッフルのときだけ飛ばされる曲")
            } else if data.skipShuffleOnly.isEmpty {
                Text("条件に合う曲はありませんでした。")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(Array(data.skipShuffleOnly.prefix(5))) { row in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(row.title).font(.subheadline).lineLimit(1)
                            Text(row.artist)
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 1) {
                            Text("\(Format.percent(row.shuffleRate)) / \(Format.percent(row.nonShuffleRate))")
                                .font(.subheadline).foregroundStyle(.secondary)
                                .monospacedDigit()
                            Text("シャッフル\(Format.count(row.shufflePlays))回、通常\(Format.count(row.nonShufflePlays))回")
                                .font(.caption2).foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                }
            }
        }
    }

    private func skipHabitText(_ data: EntertainmentData) -> some View {
        VStack(alignment: .leading, spacing: Theme.spaceS) {
            Text("飛ばしやすい時間").font(.subheadline.weight(.semibold))
            Text(habitSentence(data))
                .font(.subheadline).foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    private func habitSentence(_ data: EntertainmentData) -> String {
        let bands = data.bandRates.filter { $0.plays >= 100 }
        let weekdays = data.weekdayRates.filter { $0.plays >= 100 }
        var parts: [String] = []
        if let peak = bands.max(by: { $0.rate < $1.rate }) {
            parts.append("時間帯では\(peak.label)が最も高く、スキップ率は\(Format.percent(peak.rate))です")
        }
        if let peak = weekdays.max(by: { $0.rate < $1.rate }) {
            parts.append("曜日では\(peak.label)が\(Format.percent(peak.rate))で最も高くなっています")
        }
        return parts.isEmpty
            ? "時間帯や曜日の癖を見るには、もう少し再生記録が必要です。"
            : parts.joined(separator: "。") + "。"
    }

    // MARK: - 初聴取記念日

    @ViewBuilder
    private var anniversarySection: some View {
        CollapsibleSection(title: "初聴取記念日", detail: "今日から前後7日") {
            Card {
                if let rows = entertainment?.anniversaries, !rows.isEmpty {
                    VStack(spacing: Theme.spaceS) {
                        ForEach(rows) { row in
                            HStack(alignment: .firstTextBaseline) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(row.title).font(.subheadline).lineLimit(1)
                                    Text("\(row.artist)（初聴取は\(Format.japaneseDay(row.firstPlayed))）")
                                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 1) {
                                    Text(anniversaryLabel(row))
                                        .font(.subheadline)
                                        .foregroundStyle(row.diffDays == 0
                                                         ? Theme.accent : Color.secondary)
                                        .monospacedDigit()
                                    Text("\(Format.count(row.plays))回再生")
                                        .font(.caption2).foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                            }
                        }
                    }
                } else {
                    if entertainment == nil {
                        LoadingRow(text: "記念日を計算しています")
                    } else {
                        Text("今日から7日以内に初聴取記念日はありません。")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func anniversaryLabel(_ row: AnniversaryRow) -> String {
        if row.diffDays == 0 { return "今日で\(row.years)年" }
        if row.diffDays > 0 { return "\(row.diffDays)日後に\(row.years)年" }
        return "\(-row.diffDays)日前に\(row.years)年"
    }

    private func hoursLabel(_ ms: Int) -> String {
        let hours = Double(ms) / 3_600_000
        if hours >= 100 { return "\(Format.count(Int(hours.rounded())))時間" }
        return String(format: "%.1f時間", hours)
    }

    // MARK: - 今日の掘り起こし（Web版と共通の考え方）

    private struct DigItem {
        var title: String
        var artist: String
        var fact: String
        var actionDate: Date? = nil
    }

    /// 初聴取記念日／1年前の今日／埋もれた名曲から、日付で決定的に1つ選ぶ。
    @ViewBuilder
    private func todayDigSection(_ aggregate: ListeningAggregate) -> some View {
        let items = digCandidates(aggregate)
        if !items.isEmpty {
            let dayOfYear = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 1
            let item = items[dayOfYear % items.count]
            VStack(alignment: .leading, spacing: Theme.spaceS) {
                SectionLabel(title: "今日の掘り起こし")
                Card {
                    HStack(alignment: .top, spacing: Theme.spaceM) {
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .fill(Theme.accent)
                            .frame(width: 3)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: Theme.spaceS) {
                            Text(item.title)
                                .font(.title3.weight(.bold))
                                .fixedSize(horizontal: false, vertical: true)
                            Text(item.artist)
                                .font(.subheadline).foregroundStyle(.secondary)
                            Text(item.fact)
                                .font(.subheadline)
                                .monospacedDigit()
                                .fixedSize(horizontal: false, vertical: true)
                            if let date = item.actionDate {
                                Button("その日を見る") { selectedDate = date }
                                    .buttonStyle(.bordered)
                                    .tint(Theme.accent)
                                    .frame(minHeight: 44)
                            }
                        }
                    }
                }
            }
        }
    }

    private func digCandidates(_ aggregate: ListeningAggregate) -> [DigItem] {
        var items: [DigItem] = []
        let todayKey = Format.dayKey.string(from: Date())
        let todaySuffix = String(todayKey.suffix(5))          // MM-dd
        let currentYear = Int(todayKey.prefix(4)) ?? 0

        // 初聴取記念日（1年以上前、同じ月日）
        let anniversaries = aggregate.tracks.values
            .filter { stat in
                stat.firstPlayed.count == 10
                    && String(stat.firstPlayed.suffix(5)) == todaySuffix
                    && (Int(stat.firstPlayed.prefix(4)) ?? currentYear) < currentYear
            }
            .sorted { $0.plays > $1.plays }
            .prefix(3)
        for stat in anniversaries {
            let years = currentYear - (Int(stat.firstPlayed.prefix(4)) ?? currentYear)
            items.append(DigItem(
                title: stat.title, artist: stat.artist,
                fact: "\(years)年前の今日、初めて聴きました。計\(Format.count(stat.plays))回聴いている曲です。"))
        }

        // 1年前の今日いちばん聴いた曲
        if let date = Calendar.current.date(byAdding: .year, value: -1, to: Date()),
           let dayStat = aggregate.days[Format.dayKey.string(from: date)],
           let top = dayStat.tracks.max(by: { $0.value < $1.value }),
           let stat = aggregate.tracks[top.key] {
            items.append(DigItem(
                title: stat.title, artist: stat.artist,
                fact: "1年前の今日、\(Format.count(top.value))回聴いていました。",
                actionDate: date))
        }

        // 埋もれた名曲
        let cutoff = Format.dayKey.string(
            from: Calendar.current.date(byAdding: .year, value: -2, to: Date()) ?? Date())
        let buried = aggregate.tracks.values
            .filter { $0.plays >= 10 && !$0.lastPlayed.isEmpty && $0.lastPlayed < cutoff }
            .sorted { $0.plays > $1.plays }
            .prefix(3)
        for stat in buried {
            items.append(DigItem(
                title: stat.title, artist: stat.artist,
                fact: "最後に聴いたのは\(Format.japaneseDay(stat.lastPlayed))。計\(Format.count(stat.plays))回聴いた曲です。"))
        }
        return items
    }

    // MARK: - 月ごとの再生時間（焦点は最大の月1つだけ朱色）

    private func monthlyTotals(_ aggregate: ListeningAggregate) -> [(month: String, ms: Int)] {
        var byMonth: [String: Int] = [:]
        for (day, stat) in aggregate.days where day.count >= 7 {
            byMonth[String(day.prefix(7)), default: 0] += stat.msPlayed
        }
        return byMonth.keys.sorted().map { (month: $0, ms: byMonth[$0] ?? 0) }
    }

    @ViewBuilder
    private func monthlySection(_ aggregate: ListeningAggregate) -> some View {
        let months = monthlyTotals(aggregate)
        if months.count >= 2, let peak = months.max(by: { $0.ms < $1.ms }), peak.ms > 0 {
            VStack(alignment: .leading, spacing: Theme.spaceS) {
                SectionLabel(title: "月ごとの再生時間",
                             detail: "朱色は最も長く聴いた月")
                Card {
                    VStack(alignment: .leading, spacing: Theme.spaceS) {
                        HStack(alignment: .bottom, spacing: 2) {
                            ForEach(months, id: \.month) { item in
                                RoundedRectangle(cornerRadius: 2, style: .continuous)
                                    .fill(item.month == peak.month
                                          ? Theme.accent
                                          : Color.primary.opacity(0.16))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: max(4, 96 * CGFloat(item.ms) / CGFloat(peak.ms)))
                            }
                        }
                        .frame(height: 96, alignment: .bottom)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(Theme.lineStrong).frame(height: 1)
                        }
                        HStack {
                            Text(Format.japaneseMonth(months.first?.month ?? ""))
                            Spacer()
                            Text("\(Format.japaneseMonth(peak.month))に\(peak.ms / 3_600_000)時間")
                                .foregroundStyle(Theme.accent)
                            Spacer()
                            Text(Format.japaneseMonth(months.last?.month ?? ""))
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    }
                }
            }
        }
    }
}
