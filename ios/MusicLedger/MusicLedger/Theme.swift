import SwiftUI
import UIKit

/// Spotify統計のテーマ。
/// 紙色の背景、墨色の文字、強い色は青色1色のみ。余白は 8 / 16 / 24。
enum Theme {
    static let accent = Color(red: 0.130, green: 0.380, blue: 0.780) // 青
    static let accentSoft = accent.opacity(0.12)
    /// 全曲制覇（100%）のときだけ使う深緑。意味のある色なので例外として1つ。
    static let complete = Color(red: 0.118, green: 0.373, blue: 0.243)
    /// 一覧の制覇率バー用。青色は詳細の大きなバーだけに残し、一覧では競合させない。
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
    /// 罫線より一段だけ濃い線（帳簿の見出し下など、区切りの強弱用）
    static let lineStrong = Color.primary.opacity(0.22)
    /// 順位・棒グラフの非焦点色。青色は1位／ピーク／選択中だけに使う
    static let barMuted = Color.primary.opacity(0.32)

    static let radiusCard: CGFloat = 16
    static let radiusControl: CGFloat = 10

    /// 全画面共通の動き。跳ねさせず、短く収める
    static let spring = Animation.spring(response: 0.35, dampingFraction: 1.0)
}

/// 影を使わず、細い境界線だけで区切る面。
struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(Theme.spaceM)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusCard, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.radiusCard, style: .continuous)
                    .strokeBorder(Theme.line, lineWidth: 1)
            )
    }
}

struct SectionLabel: View {
    let title: String
    var detail: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.spaceS) {
            // 帳簿の見出し印。青色の小さな縦罫を全画面の節の署名にする
            RoundedRectangle(cornerRadius: 1, style: .continuous)
                .fill(Theme.accent)
                .frame(width: 3, height: 13)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                .accessibilityHidden(true)
            Text(title).font(.subheadline.weight(.semibold))
            Spacer()
            if let detail {
                Text(detail).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// 折りたためる節。初期状態は開いたまま（よく使う項目を隠さない）、
/// 長い一覧だけ利用者が畳めるようにする。
struct CollapsibleSection<Content: View>: View {
    let title: String
    var detail: String? = nil
    /// 開閉状態を覚える（初期状態は開いたまま）
    @AppStorage private var expanded: Bool
    @ViewBuilder var content: Content

    init(title: String, detail: String? = nil,
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.detail = detail
        _expanded = AppStorage(wrappedValue: true,
                               "ui.collapsible.\(title)")
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.spaceS) {
            Button {
                withAnimation(Theme.spring) { expanded.toggle() }
            } label: {
                HStack(spacing: Theme.spaceS) {
                    SectionLabel(title: title, detail: detail)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(expanded ? 0 : -90))
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(expanded ? "開いています" : "閉じています")
            if expanded { content }
        }
    }
}

/// 空状態。説明は短く、次の一手のボタンまでを1か所に置く。
struct EmptyStateView: View {
    var systemImage: String
    var title: String
    var message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.spaceS) {
            Image(systemName: systemImage)
                .font(.title2.weight(.light))
                .foregroundStyle(Theme.accent)
                .accessibilityHidden(true)
            Text(title)
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                Button(action: action) {
                    Label(actionTitle, systemImage: "square.and.arrow.down")
                        .padding(.horizontal, Theme.spaceM)
                        .frame(minHeight: 44)
                }
                .primaryButton()
                .padding(.top, Theme.spaceS)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Theme.spaceS)
    }
}

/// 計算中・読み込み中の1行。文言だけの待ち表示にしない。
struct LoadingRow: View {
    var text: String

    var body: some View {
        HStack(spacing: Theme.spaceS) {
            ProgressView().controlSize(.small)
            Text(text).font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

/// 「もっと見る」ボタン。一覧の末尾で共通に使う。
struct MoreButton: View {
    var remaining: Int
    var unit: String = "件"
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text("もっと見る")
                Text("残り \(Format.count(remaining)) \(unit)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .font(.subheadline.weight(.medium))
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.accent)
    }
}

/// 検索欄。消去ボタン付きで、絞り込み解除を1タップにする。
struct SearchField: View {
    var placeholder: String
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: Theme.spaceS) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(placeholder, text: $text)
                .focused($focused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onSubmit { focused = false }
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("絞り込みを消す")
            }
        }
        .padding(.leading, 12)
        .frame(minHeight: 44)
        .background(Theme.cardBackground,
                    in: RoundedRectangle(cornerRadius: Theme.radiusControl, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.radiusControl, style: .continuous)
                .strokeBorder(focused ? Theme.accent.opacity(0.55) : Theme.line, lineWidth: 1)
        )
        .animation(Theme.spring, value: focused)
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
/// （一覧は無彩色、詳細だけ青色、100%は深緑）。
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
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(Theme.spring, value: configuration.isPressed)
    }
}

extension View {
    func pressable() -> some View { buttonStyle(PressableButtonStyle()) }
}

/// 浮遊する操作バー専用のガラス面。本文・一覧には使わない。
/// iOS 26ではLiquid Glass、それ以前は素材（ultraThinMaterial）。
struct FloatingGlassBarModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .padding(.horizontal, Theme.spaceM)
                .padding(.vertical, Theme.spaceS)
                .glassEffect(.regular, in: Capsule())
        } else {
            content
                .padding(.horizontal, Theme.spaceM)
                .padding(.vertical, Theme.spaceS)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1))
                .shadow(color: .black.opacity(0.12), radius: 12, x: 0, y: 4)
        }
    }
}

extension View {
    func floatingGlassBar() -> some View {
        modifier(FloatingGlassBarModifier())
    }
}
