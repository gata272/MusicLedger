import SwiftUI
import UIKit

/// Spotify統計のテーマ。
/// 紙色の背景、墨色の文字、強い色は朱色1色のみ。余白は 8 / 16 / 24。
enum Theme {
    static let accent = Color(red: 0.780, green: 0.243, blue: 0.114) // 朱色
    static let accentSoft = accent.opacity(0.12)
    /// 全曲制覇（100%）のときだけ使う深緑。意味のある色なので例外として1つ。
    static let complete = Color(red: 0.118, green: 0.373, blue: 0.243)
    /// 一覧の制覇率バー用。朱色は詳細の大きなバーだけに残し、一覧では競合させない。
    static let barNeutral = Color.primary.opacity(0.45)

    static let spaceS: CGFloat = 8
    static let spaceM: CGFloat = 16
    static let spaceL: CGFloat = 24
    static let spaceXL: CGFloat = 40

    /// 紙色（ライト）/ 墨に近い暗色（ダーク）
    static let pageBackground = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.086, green: 0.078, blue: 0.059, alpha: 1)
            : UIColor(red: 0.980, green: 0.973, blue: 0.957, alpha: 1)
    })
    static let cardBackground = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.125, green: 0.114, blue: 0.090, alpha: 1)
            : UIColor.white
    })
    static let line = Color.primary.opacity(0.10)
}

/// 影を使わず、細い境界線だけで区切る面。
struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(Theme.spaceM)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Theme.line, lineWidth: 1)
            )
    }
}

struct SectionLabel: View {
    let title: String
    var detail: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.subheadline.weight(.semibold))
            Spacer()
            if let detail {
                Text(detail).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
    }
}

/// ラベルと値を左右に並べる行。
struct InfoRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.spaceM) {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .textSelection(.enabled)
        }
        .font(.subheadline)
    }
}

enum Format {
    static func bytes(_ n: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file)
    }

    static let dateOnly: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ja_JP")
        f.dateFormat = "yyyy年M月d日(E)"
        return f
    }()

    static let dayKey: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Asia/Tokyo")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func percent(_ ratio: Double) -> String {
        String(format: "%.1f%%", ratio * 100)
    }

    /// 桁区切り付きの件数（例: 145,432）。
    static func count(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    /// "2023-02-19" を「2023年2月19日」に。読めなければそのまま返す。
    static func japaneseDay(_ key: String) -> String {
        let parts = key.split(separator: "-")
        guard parts.count == 3, let y = Int(parts[0]),
              let m = Int(parts[1]), let d = Int(parts[2]) else { return key }
        return "\(y)年\(m)月\(d)日"
    }

    /// "2023-02" を「2023年2月」に。
    static func japaneseMonth(_ key: String) -> String {
        let parts = key.split(separator: "-")
        guard parts.count == 2, let y = Int(parts[0]),
              let m = Int(parts[1]) else { return key }
        return "\(y)年\(m)月"
    }
}

/// 制覇率バー。溝は沈んだ無彩色、塗りは呼び出し側が色を決める
/// （一覧は無彩色、詳細だけ朱色、100%は深緑）。
struct CompletionBar: View {
    let ratio: Double
    let color: Color
    var height: CGFloat = 6
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08))
                Capsule().fill(color)
                    .frame(width: geo.size.width * min(max(ratio, 0), 1))
            }
        }
        .frame(height: height)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: ratio)
        .accessibilityHidden(true)
    }
}

/// 主ボタン。iOS 26では本物のLiquid Glass（glassProminent）、
/// それ以前は従来のborderedProminent。ガラスは浮遊する操作部品にだけ使う。
struct PrimaryButtonModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.buttonStyle(.glassProminent).tint(Theme.accent)
        } else {
            content.buttonStyle(.borderedProminent).tint(Theme.accent)
        }
    }
}

extension View {
    func primaryButton() -> some View {
        modifier(PrimaryButtonModifier())
    }
}

/// 押した瞬間に少し縮むボタン。タップの手応えを即時に返す（apple_design_feel）。
struct PressableButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

extension View {
    func pressable() -> some View { buttonStyle(PressableButtonStyle()) }
}
