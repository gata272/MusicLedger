import SwiftUI

// 統計側の共通部品。灰色の箱を並べず、帳簿のように罫線と等幅数字で見せる。
// 青色は「いちばん」の1か所だけ（1位・主数値）に使う。

/// サマリー用の数値。上罫線＋大きな等幅数字が署名。
struct StatCardView: View {
    var title: String
    var value: String
    var sub: String = ""
    /// 主数値（総再生時間など）だけ青色にする
    var accent: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Rectangle()
                .fill(accent ? Theme.accent : Theme.lineStrong)
                .frame(height: accent ? 2 : 1)
                .padding(.bottom, 5)
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(accent ? Theme.accent : Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            if !sub.isEmpty {
                Text(sub)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

/// ハイライト用の数値。StatCardViewより一段静かに。
struct InsightCardView: View {
    var title: String
    var value: String
    var sub: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Rectangle()
                .fill(Theme.line)
                .frame(height: 1)
                .padding(.bottom, 5)
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(value)
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if !sub.isEmpty {
                Text(sub)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

/// ランキングの1行（アーティスト／曲 共用）。行を独立したViewにして型チェックを軽くする。
/// 順位色は金銀銅に分けず、1位だけ青色。棒も1位だけ青色で、残りは無彩色。
struct RankRowView: View {
    var rank: Int
    var name: String
    var sub: String
    var big: String
    var small: String
    var fraction: Double   // 1位を1としたバーの割合

    var body: some View {
        VStack(spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(rank)")
                    .font(.body.weight(rank == 1 ? .bold : .semibold))
                    .monospacedDigit()
                    .foregroundStyle(rank == 1 ? Theme.accent : Color.secondary)
                    .frame(width: 30, alignment: .trailing)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name)
                        .fontWeight(rank == 1 ? .bold : .semibold)
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                    if !sub.isEmpty {
                        Text(sub)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: Theme.spaceS)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(big)
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .foregroundStyle(Color.primary)
                    Text(small)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.07))
                    Capsule()
                        .fill(rank == 1 ? Theme.accent : Theme.barMuted)
                        .frame(width: geo.size.width * CGFloat(min(max(fraction, 0.015), 1)))
                }
            }
            .frame(height: 3)
            .padding(.leading, 40)
            .accessibilityHidden(true)
        }
        .padding(.vertical, 5)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(rank)位、\(name)、\(big)")
    }
}

/// 日ごとのリストの1行。fractionを渡すと、その期間の最大日を1とした細い棒が付く。
struct DayRowView: View {
    var row: DayAgg
    var fraction: Double? = nil

    var body: some View {
        VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(Fmt.date(row.date))
                    .fontWeight(.semibold)
                    .monospacedDigit()
                Text("（\(Fmt.weekdayNames[Calendar.current.component(.weekday, from: row.date) - 1])）")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text(Fmt.dur(ms: row.ms))
                        .fontWeight(.semibold)
                        .monospacedDigit()
                    Text("\(Fmt.num(row.plays)) 回")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            if let fraction {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.07))
                        Capsule()
                            .fill(fraction >= 0.999 ? Theme.accent : Theme.barMuted)
                            .frame(width: geo.size.width * CGFloat(min(max(fraction, 0.01), 1)))
                    }
                }
                .frame(height: 3)
                .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}
