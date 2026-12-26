import SwiftUI
import UIKit

/// シェア用のまとめカード。アプリと同じ紙色・墨色・朱色1色の帳簿として描く。
/// ImageRendererで画像化して共有する（画面の配色設定に依らず常に紙色）。
struct ShareCardView: View {
    var periodLabel: String
    var totalMs: Int
    var totalPlays: Int
    var topArtists: [ArtistAgg]
    var topTracks: [TrackAgg]
    var streak: Int
    var bestDayLabel: String

    private let paper = Color(red: 0.980, green: 0.973, blue: 0.957)
    private let ink = Color(red: 0.110, green: 0.102, blue: 0.086)
    private let inkSoft = Color(red: 0.110, green: 0.102, blue: 0.086).opacity(0.55)
    private let rule = Color(red: 0.110, green: 0.102, blue: 0.086).opacity(0.14)

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 12) {
                // 朱印のような印。カードの署名はこれ1つ
                Text("聴")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Theme.accent,
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("私のSpotify統計")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(ink)
                    Text(periodLabel)
                        .font(.system(size: 13, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(inkSoft)
                }
                Spacer()
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("総再生時間")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(inkSoft)
                Text(Fmt.dur(ms: totalMs))
                    .font(.system(size: 44, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text("\(Fmt.num(totalPlays)) 回再生")
                    .font(.system(size: 13, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Theme.accent)
            }

            cardSection(title: "よく聴いたアーティスト") {
                ForEach(Array(topArtists.prefix(5).enumerated()), id: \.offset) { i, a in
                    cardRow(rank: i + 1, name: a.name, value: Fmt.dur(ms: a.ms))
                }
            }

            cardSection(title: "よく聴いた曲") {
                ForEach(Array(topTracks.prefix(5).enumerated()), id: \.offset) { i, t in
                    cardRow(rank: i + 1, name: t.name, value: "\(Fmt.num(t.plays)) 回")
                }
            }

            Spacer(minLength: 0)

            HStack(spacing: 18) {
                Label("最長 \(Fmt.num(streak)) 日連続", systemImage: "flame")
                Label("いちばん聴いた日 \(bestDayLabel)", systemImage: "calendar")
            }
            .font(.system(size: 12, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(inkSoft)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        .padding(26)
        .frame(width: 360, height: 560, alignment: .topLeading)
        .background(paper)
        .overlay(
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .strokeBorder(rule, lineWidth: 1)
        )
    }

    private func cardSection<Content: View>(title: String,
                                            @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(Theme.accent)
                    .frame(width: 3, height: 12)
                Text(title)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(ink)
            }
            .padding(.bottom, 6)
            content()
        }
    }

    private func cardRow(rank: Int, name: String, value: String) -> some View {
        VStack(spacing: 0) {
            if rank > 1 {
                Rectangle().fill(rule).frame(height: 1)
            }
            HStack(spacing: 10) {
                Text("\(rank)")
                    .font(.system(size: 14, weight: rank == 1 ? .bold : .semibold))
                    .monospacedDigit()
                    .foregroundStyle(rank == 1 ? Theme.accent : inkSoft)
                    .frame(width: 18, alignment: .trailing)
                Text(name)
                    .font(.system(size: 14, weight: rank == 1 ? .bold : .semibold))
                    .foregroundStyle(ink)
                    .lineLimit(1)
                Spacer(minLength: 12)
                Text(value)
                    .font(.system(size: 13, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(inkSoft)
            }
            .padding(.vertical, 6)
        }
    }
}

/// .sheet(item:) で渡すための共有画像
struct ShareableImage: Identifiable {
    let id = UUID()
    let image: UIImage
}

/// UIActivityViewController のラッパー
struct ActivityView: UIViewControllerRepresentable {
    var items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
