import SwiftUI

// MARK: - 画面

struct ArchaeologyView: View {
    @EnvironmentObject private var store: StatsStore
    var goToData: () -> Void = {}
    @State private var selectedDate = Date()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.spaceL) {
                    if let aggregate = store.aggregate {
                        todayDigSection(aggregate)
                        summarySection(aggregate)
                        monthlySection(aggregate)
                        archaeologySection(aggregate)
                        buriedSection(aggregate)
                        skipSection(aggregate)
                    } else {
                        emptySection
                    }
                }
                .padding(Theme.spaceM)
            }
            .background(Theme.pageBackground)
            .navigationTitle("聴取考古学")
        }
    }

    private var emptySection: some View {
        VStack(alignment: .leading, spacing: Theme.spaceM) {
            Text("Spotifyの再生履歴から、\nあの日何を聴いていたかを掘り起こします")
                .font(.headline)
            Text("「データ」タブで履歴を読み込むと、ここに掘り起こしが並びます。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button {
                goToData()
            } label: {
                Label("データタブで履歴を読み込む", systemImage: "folder")
                    .padding(.horizontal, Theme.spaceM)
            }
            .primaryButton()
        }
    }

    private func summarySection(_ aggregate: ListeningAggregate) -> some View {
        VStack(alignment: .leading, spacing: Theme.spaceS) {
            SectionLabel(title: "履歴の概要")
            Card {
                VStack(spacing: Theme.spaceS) {
                    InfoRow(label: "総再生回数", value: "\(Format.count(aggregate.totalPlays))回")
                    InfoRow(label: "総再生時間",
                            value: "\(aggregate.totalMs / 3_600_000)時間\((aggregate.totalMs / 60_000) % 60)分")
                    InfoRow(label: "曲の種類", value: "\(Format.count(aggregate.tracks.count))曲")
                    InfoRow(label: "期間",
                            value: "\(Format.japaneseDay(aggregate.firstDay)) 〜 \(Format.japaneseDay(aggregate.lastDay))")
                }
            }
        }
    }

    private func archaeologySection(_ aggregate: ListeningAggregate) -> some View {
        let dayKey = Format.dayKey.string(from: selectedDate)
        let dayStat = aggregate.days[dayKey]
        let topTracks: [(stat: TrackStat, count: Int)] = (dayStat?.tracks ?? [:])
            .compactMap { key, count in
                aggregate.tracks[key].map { (stat: $0, count: count) }
            }
            .sorted { $0.count > $1.count }
            .prefix(10)
            .map { $0 }
        return VStack(alignment: .leading, spacing: Theme.spaceS) {
            SectionLabel(title: "あの日、何を聴いていたか")
            HStack(spacing: Theme.spaceM) {
                DatePicker("日付", selection: $selectedDate, displayedComponents: .date)
                    .labelsHidden()
                Button("1年前の今日を見る") {
                    if let date = Calendar.current.date(byAdding: .year, value: -1, to: Date()) {
                        selectedDate = date
                    }
                }
                .buttonStyle(.bordered)
                .tint(Theme.accent)
            }
            Card {
                if let dayStat {
                    VStack(alignment: .leading, spacing: Theme.spaceS) {
                        Text("\(Format.count(dayStat.plays))回、\(Format.count(dayStat.msPlayed / 60_000))分聴いていました")
                            .font(.subheadline.weight(.medium))
                        ForEach(topTracks, id: \.stat.key) { item in
                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.stat.title).font(.subheadline).lineLimit(1)
                                    Text(item.stat.artist)
                                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                Text("\(Format.count(item.count))回")
                                    .font(.subheadline).foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                    }
                } else {
                    Text("この日の再生記録はありません。別の日付を選ぶか、1年前の今日を見てください。")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func buriedSection(_ aggregate: ListeningAggregate) -> some View {
        // 2年以上聴いていないのに、かつて10回以上聴いた曲
        let cutoff = Format.dayKey.string(
            from: Calendar.current.date(byAdding: .year, value: -2, to: Date()) ?? Date())
        let buried = aggregate.tracks.values
            .filter { $0.plays >= 10 && !$0.lastPlayed.isEmpty && $0.lastPlayed < cutoff }
            .sorted { $0.plays > $1.plays }
            .prefix(10)
        return VStack(alignment: .leading, spacing: Theme.spaceS) {
            SectionLabel(title: "埋もれた名曲", detail: "2年以上ご無沙汰")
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

    private func skipSection(_ aggregate: ListeningAggregate) -> some View {
        let skippers = aggregate.tracks.values
            .filter { $0.plays >= 10 }
            .sorted {
                Double($0.skips) / Double($0.plays) > Double($1.skips) / Double($1.plays)
            }
            .prefix(10)
        return VStack(alignment: .leading, spacing: Theme.spaceS) {
            SectionLabel(title: "スキップ率の高い曲", detail: "10回以上再生")
            Card {
                if skippers.isEmpty {
                    Text("10回以上再生した曲がまだありません。")
                        .font(.subheadline).foregroundStyle(.secondary)
                } else {
                VStack(spacing: Theme.spaceS) {
                    ForEach(Array(skippers.enumerated()), id: \.element.key) { index, stat in
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(stat.title).font(.subheadline).lineLimit(1)
                                Text(stat.artist)
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Text(Format.percent(Double(stat.skips) / Double(stat.plays)))
                                .font(.subheadline)
                                .foregroundStyle(index == 0 ? Theme.accent : Color.secondary)
                                .monospacedDigit()
                        }
                    }
                }
                }
            }
        }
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
                    VStack(alignment: .leading, spacing: Theme.spaceS) {
                        Text(item.title).font(.title3.weight(.semibold))
                        Text(item.artist).font(.subheadline).foregroundStyle(.secondary)
                        Text(item.fact).font(.subheadline)
                        if let date = item.actionDate {
                            Button("その日を見る") { selectedDate = date }
                                .buttonStyle(.bordered)
                                .tint(Theme.accent)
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
