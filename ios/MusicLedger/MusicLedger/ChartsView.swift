import SwiftUI
import Charts

/// グラフの1本分
struct BarItem: Identifiable {
    var id: String { label }
    var label: String       // 選択の識別と読み上げ表示に使う
    var value: Int
    var sub: String = ""    // 読み上げ表示の補足（例：再生回数）
}

/// タップで値が大きく表示される棒グラフ（Web版のタップ表示をネイティブで再現）
struct SimpleBarChart: View {
    var items: [BarItem]
    var valueFormat: (Int) -> String
    var showAxisLabels: Bool = true
    @State private var selected: String?

    /// 朱色は意味のある1本だけ：選択中、未選択なら最大値（ピーク）
    private var peakLabel: String? {
        items.max(by: { $0.value < $1.value })?.label
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.spaceS) {
            Chart(items) { item in
                BarMark(
                    x: .value("項目", item.label),
                    y: .value("値", item.value)
                )
                .foregroundStyle(item.label == (selected ?? peakLabel)
                                 ? Theme.accent : Theme.barMuted)
                .cornerRadius(2)
            }
            .chartXSelection(value: $selected)
            .chartXAxis(showAxisLabels ? .automatic : .hidden)
            .chartYAxis {
                AxisMarks(position: .leading) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(Theme.line)
                    AxisValueLabel()
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .frame(height: 170)
            .animation(Theme.spring, value: selected)

            // 読み出しは高さを固定し、選択のたびに画面が跳ねないようにする
            HStack(alignment: .firstTextBaseline, spacing: Theme.spaceS) {
                if let sel = items.first(where: { $0.label == (selected ?? peakLabel) }) {
                    Text(sel.label)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(valueFormat(sel.value))
                        .font(.title3.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.accent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if !sel.sub.isEmpty {
                        Text(sel.sub)
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(selected == nil ? "ピーク" : "棒をタップで切替")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Text("データがありません")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: 32)
            .overlay(alignment: .top) {
                Rectangle().fill(Theme.line).frame(height: 1)
            }
            .padding(.top, Theme.spaceS)
        }
    }
}

/// 月ごと／日ごと／時間帯／曜日別のグラフタブ
struct ChartsView: View {
    @EnvironmentObject private var store: StatsStore
    @EnvironmentObject private var model: AppModel
    @AppStorage("ui.chartDaySort") private var daySort: Int = 0   // 0=日付が新しい順 1=再生時間順 2=再生回数順
    @State private var dayShown: Int = 31

    private var list: [PlayEntry] { model.filtered(store.entries) }
    private var scoped: [PlayEntry] {
        model.artist.isEmpty ? list : list.filter { $0.artist == model.artist }
    }

    var body: some View {
        // filled（全日埋め）は複数プロパティから参照されるため、入口で1回だけ作る
        let filled = DayAggregator.filledDays(scoped)
        let months = monthItems
        let days = filled.map { row in
            BarItem(label: Fmt.date(row.date), value: row.ms, sub: "\(Fmt.num(row.plays)) 回")
        }
        let hours = hourItems
        let weekdays = weekdayItems
        let dayRows = sortedDayRows
        let note = dayNote(filled: filled)
        return NavigationStack {
            List {
                if !model.artist.isEmpty {
                    Section {
                        HStack(spacing: Theme.spaceS) {
                            Image(systemName: "line.3.horizontal.decrease.circle")
                                .foregroundStyle(Theme.accent)
                                .accessibilityHidden(true)
                            Text("「\(model.artist)」で絞り込み中")
                                .font(.subheadline)
                                .lineLimit(1)
                            Spacer()
                            Button("解除") { model.artist = "" }
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(Theme.accent)
                                .frame(minWidth: 44, minHeight: 44)
                        }
                    }
                }

                Section("月ごとの再生時間") {
                    SimpleBarChart(items: months, valueFormat: { Fmt.dur(ms: $0) })
                }

                Section("日ごとの再生") {
                    SimpleBarChart(items: days, valueFormat: { Fmt.dur(ms: $0) }, showAxisLabels: days.count <= 62)
                    Picker("並び替え", selection: $daySort) {
                        Text("日付が新しい順").tag(0)
                        Text("再生時間順").tag(1)
                        Text("再生回数順").tag(2)
                    }
                    .pickerStyle(.segmented)
                    let maxDayMs = dayRows.map(\.ms).max() ?? 0
                    ForEach(Array(dayRows.prefix(dayShown).enumerated()), id: \.offset) { _, row in
                        DayRowView(row: row,
                                   fraction: maxDayMs > 0
                                       ? Double(row.ms) / Double(maxDayMs) : nil)
                    }
                    if dayRows.count > dayShown {
                        MoreButton(remaining: dayRows.count - dayShown, unit: "日") {
                            dayShown += 62
                        }
                    }
                    if let note {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("時間帯ごとの再生回数") {
                    SimpleBarChart(items: hours, valueFormat: { "\(Fmt.num($0)) 回" })
                }

                Section("曜日ごとの再生時間") {
                    SimpleBarChart(items: weekdays, valueFormat: { Fmt.dur(ms: $0) })
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.pageBackground)
            .navigationTitle("グラフ")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    // MARK: - 集計

    private var monthItems: [BarItem] {
        var map: [Int: Int] = [:]
        var order: [Int] = []
        for e in scoped {
            if map[e.mon] == nil { order.append(e.mon) }
            map[e.mon, default: 0] += e.ms
        }
        // entriesは時系列順なので、出現順＝月順になる
        return order.map { BarItem(label: Fmt.monthLabel(mon: $0), value: map[$0] ?? 0) }
    }

    private var sortedDayRows: [DayAgg] {
        let rows = DayAggregator.daysPresent(scoped)
        switch daySort {
        case 1: return rows.sorted { $0.ms != $1.ms ? $0.ms > $1.ms : $0.plays > $1.plays }
        case 2: return rows.sorted { $0.plays != $1.plays ? $0.plays > $1.plays : $0.ms > $1.ms }
        default: return rows.sorted { $0.date > $1.date }
        }
    }

    private func dayNote(filled rows: [DayAgg]) -> String? {
        guard !rows.isEmpty, let best = rows.max(by: { $0.ms < $1.ms }) else { return nil }
        let total = rows.reduce(0) { $0 + $1.ms }
        let avg = rows.isEmpty ? 0 : total / rows.count
        let active = rows.filter { $0.plays > 0 }.count
        return "最も多かった日：\(Fmt.date(best.date))（\(Fmt.dur(ms: best.ms)) ／ \(Fmt.num(best.plays))回）／ 1日平均 \(Fmt.dur(ms: avg)) ／ 聴いた日 \(Fmt.num(active))日（期間 \(Fmt.num(rows.count))日中）"
    }

    private var hourItems: [BarItem] {
        var plays = [Int](repeating: 0, count: 24)
        for e in scoped {
            plays[e.hour] += 1
        }
        return (0..<24).map { BarItem(label: "\($0)時台", value: plays[$0]) }
    }

    private var weekdayItems: [BarItem] {
        var ms = [Int](repeating: 0, count: 7)
        for e in scoped {
            ms[e.wd] += e.ms
        }
        return (0..<7).map { BarItem(label: Fmt.weekdayNames[$0] + "曜日", value: ms[$0]) }
    }
}
