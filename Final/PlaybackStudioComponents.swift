//
//  PlaybackStudioComponents.swift
//  Final
//
//  回放頁「B 級電影混音工作室」的 UI 元件。
//  只負責外觀與資訊層級：所有數值仍由呼叫端的 Binding / 常數提供，這裡不改動任何混音或匯出邏輯。
//

import SwiftUI

// MARK: - 主題色補充

extension BMovie.Palette {
    /// 浪漫戀愛：珍珠粉（大面積底色、亮面）
    static let pearlPink = Color(hex: 0xFBE3EC)
    /// 浪漫戀愛：玫瑰紅（描邊、強調）
    static let roseRed = Color(hex: 0xD7265E)
    /// 混音台面板底色
    static let consoleSteel = Color(hex: 0x1A1513)
}

// MARK: - 開發者模式

/// Debug 狀態入口預設不顯示（Debug / Release Build 皆同），一般使用者看不到。
/// 開發時需要追蹤診斷，可在 Scheme 的啟動參數加入 `-developerModeEnabled YES`，
/// 或在 UserDefaults 寫入同名布林值，入口就會出現。
enum DeveloperMode {
    static let defaultsKey = "developerModeEnabled"

    static var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: defaultsKey)
    }
}

// MARK: - 音效顯示名稱（僅 UI 層，不更動實際檔案）

enum SoundDisplayName {
    /// 已知音檔（不含副檔名）→ 使用者友善名稱。
    private static let knownNames: [String: String] = [
        "anime-ahh": "Anime AHH",
        "careless-whisper-made-with-Voicemod": "Careless Whisper",
        "faaah": "FAAAH!",
        "huss-huss-huss-phonk": "Huss Huss Phonk",
        "g-toilet-lasers": "Toilet Lasers",
        "wo-men-chi-made-with-Voicemod": "Wo Men Chi",
        "vine-boom": "Vine Boom",
        "rizz-sound-effect": "Rizz",
        "minecraft-explosion-s": "Blocky Explosion",
        "short-explotion": "Short Explosion",
        "dun-dun-dun-sound-effect-brass_8nFBccR": "Dun Dun Dun",
        "gang-guan-luo-di": "Gang Guan Luo Di"
    ]

    /// 由實際音檔 URL 產生顯示名稱；找不到檔案時使用 fallback。
    static func name(for url: URL?, fallback: String) -> String {
        guard let url else { return fallback }
        return name(forFileName: url.lastPathComponent)
    }

    static func name(forFileName fileName: String) -> String {
        let stem = (fileName as NSString).deletingPathExtension
        if let known = knownNames[stem] { return known }

        // 未知檔名：去掉常見後綴，連字號 / 底線轉空白，每個字首字母大寫。
        let cleaned = stem
            .replacingOccurrences(of: "-made-with-Voicemod", with: "")
            .replacingOccurrences(of: "-sound-effect", with: "")
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
        return cleaned
            .split(separator: " ")
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }
}

// MARK: - 風格的工作室視覺

extension MemeStyle {
    /// 工作室頁面的主題色（浪漫戀愛改用玫瑰紅＋珍珠粉，其餘沿用原本主題色）。
    var studioAccent: Color {
        switch self {
        case .romanticLove: BMovie.Palette.romancePink
        default: accentColor
        }
    }

    /// 主題色上的深色描邊／陰影色
    var studioShadow: Color {
        switch self {
        case .romanticLove: BMovie.Palette.roseRed
        case .womenchi: BMovie.Palette.cultPurple
        case .hussHussHuss: BMovie.Palette.fireRed
        case .eyeLightning: Color(hex: 0x0A4F8A)
        case .explosion: BMovie.Palette.fireRed
        case .pointyChin: Color(hex: 0x0A6B66)
        case .bigMouth: Color(hex: 0x8A0F2A)
        case .pointyNose: Color(hex: 0x4A6B00)
        }
    }

    /// 主要 CTA 文字
    var disasterTitle: String {
        switch self {
        case .romanticLove: "製作我的浪漫災難！"
        case .hussHussHuss: "引爆我的 HUSS 災難！"
        case .eyeLightning: "發射我的雙眼雷射！"
        case .womenchi: "製作我的悲情大片！"
        case .explosion: "引爆我的爆炸災難！"
        case .pointyChin: "削尖我的下巴！"
        case .bigMouth: "張開我的血盆大口！"
        case .pointyNose: "拉長我的說謊鼻！"
        }
    }

    /// 影片框下方的 B 級電影分級標語
    var ratingTagline: String {
        switch self {
        case .romanticLove: "RATED R · 戀愛腦指數 999%"
        case .hussHussHuss: "RATED R · 晃到懷疑人生"
        case .eyeLightning: "RATED R · 請勿直視雙眼"
        case .womenchi: "RATED R · 請自備衛生紙"
        case .explosion: "RATED R · 酷的人不回頭看爆炸"
        case .pointyChin: "RATED R · 下巴鋒利請勿觸摸"
        case .bigMouth: "RATED R · 一口吞下整個畫面"
        case .pointyNose: "RATED R · 說謊鼻子會變長"
        }
    }
}

// MARK: - 頁首

/// 回放頁頁首：保留「生活印刷廠」品牌，改為 B 級電影海報式標題＋爆炸／閃電裝飾。
struct StudioHeader: View {
    let style: MemeStyle

    var body: some View {
        HStack(alignment: .center, spacing: BMovie.Spacing.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text("MEME MIXING STUDIO")
                    .font(BMovie.Typography.tagline)
                    .foregroundStyle(BMovie.Palette.explosionYellow)
                    .tracking(1.5)
                PosterText(
                    text: "生活印刷廠",
                    font: BMovie.Typography.posterCJK(34),
                    fill: BMovie.Palette.paper,
                    strokeWidth: 2.5,
                    nearShadow: style.studioShadow,
                    shadowDepth: 2.5,
                    slant: -0.12
                )
                .padding(.leading, -8)
                .padding(.vertical, -6)
                Text("今晚首映：\(style.title)")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(BMovie.Palette.mutedText)
            }

            Spacer(minLength: 0)

            ZStack {
                ComicExplosion(spikes: 12)
                    .frame(width: 70, height: 70)
                LightningBoltShape()
                    .fill(BMovie.Palette.explosionYellow)
                    .overlay(LightningBoltShape().stroke(.black, lineWidth: 2))
                    .frame(width: 22, height: 40)
                    .offset(x: 30, y: 22)
                    .rotationEffect(.degrees(12))
            }
            .accessibilityHidden(true)
        }
        .padding(.top, BMovie.Spacing.s)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - 影片海報框

/// 把影片預覽包成電影海報框：主題色外框＋硬邊陰影＋邊角宣傳標籤。
/// 標籤只壓在框線與角落，避開畫面中央（人物臉部通常所在位置）；裝飾全為靜態，不影響播放效能。
struct PosterVideoFrame<Content: View>: View {
    let style: MemeStyle
    @ViewBuilder let content: Content

    private let innerShape = RoundedRectangle(cornerRadius: 10, style: .continuous)
    private let outerShape = RoundedRectangle(cornerRadius: 16, style: .continuous)

    var body: some View {
        content
            .overlay {
                // 極淡的電影顆粒，只是一張靜態 Canvas，不參與命中測試。
                FilmGrain(density: 0.002, opacity: 0.06)
            }
            .clipShape(innerShape)
            .overlay(innerShape.strokeBorder(.black, lineWidth: 3))
            .padding(6)
            .background(outerShape.fill(style.studioAccent))
            .overlay(outerShape.strokeBorder(.black, lineWidth: 3))
            .background(outerShape.fill(Color.black).offset(x: 6, y: 6))
            .background {
                SpeedLines(color: style.studioAccent.opacity(0.16), count: 36, innerRadius: 0.45)
                    .padding(-28)
                    .drawingGroup()
            }
            .overlay(alignment: .topLeading) {
                PosterTag(text: "NOW SHOWING", fill: BMovie.Palette.explosionYellow)
                    .rotationEffect(.degrees(-6))
                    .offset(x: -6, y: -14)
            }
            .overlay(alignment: .topTrailing) {
                ZStack {
                    ComicExplosion(spikes: 10)
                    Text(style.impactWord)
                        .font(BMovie.Typography.posterLatin(15))
                        .foregroundStyle(BMovie.Palette.coal)
                        .rotationEffect(.degrees(-10))
                }
                .frame(width: 62, height: 62)
                .offset(x: 16, y: -20)
                .accessibilityHidden(true)
            }
            .overlay(alignment: .bottom) {
                PosterTag(text: style.ratingTagline, fill: BMovie.Palette.paper)
                    .rotationEffect(.degrees(-2))
                    .offset(y: 14)
            }
            .padding(.top, 14)
            .padding(.bottom, 16)
    }
}

/// 粗黑框的小型宣傳貼紙。
struct PosterTag: View {
    let text: String
    var fill: Color = BMovie.Palette.explosionYellow

    var body: some View {
        Text(text)
            .font(.caption.weight(.black).width(.condensed))
            .foregroundStyle(BMovie.Palette.coal)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(fill, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(.black, lineWidth: 2))
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(.black).offset(x: 2, y: 2))
            .accessibilityHidden(true)
    }
}

// MARK: - 混音台

/// 電影混音控制台：上方場記板條＋標題，中間是音軌（簡易控制），下方是可收合的進階剪接設定。
struct MixerConsole<Channels: View, Advanced: View>: View {
    let style: MemeStyle
    /// 進階區收合時顯示的摘要（例如「開始 0.0s・重疊 0.3s」）
    let advancedSummary: String
    let footnote: String
    @ViewBuilder let channels: Channels
    @ViewBuilder let advanced: Advanced

    @State private var isAdvancedExpanded = false

    private let shape = RoundedRectangle(cornerRadius: BMovie.Radius.card + 2, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ClapperStripes(stripeWidth: 12)
                .frame(height: 10)

            VStack(alignment: .leading, spacing: BMovie.Spacing.m) {
                header

                channels

                advancedSection

                Text(footnote)
                    .font(.caption2)
                    .foregroundStyle(BMovie.Palette.mutedText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(BMovie.Spacing.m)
        }
        .background {
            ZStack {
                BMovie.Palette.consoleSteel
                // 網點只放在右上角標題區，不壓在 Slider 後面。
                HalftoneField(color: style.studioAccent.opacity(0.22), spacing: 8, maxDotRadius: 2, focus: .topTrailing, reach: 0.3)
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(.black, lineWidth: 3))
        .background(shape.fill(style.studioShadow).offset(x: 5, y: 5))
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 0) {
                PosterText(
                    text: "片場混音台",
                    font: BMovie.Typography.posterCJK(24),
                    fill: style.studioAccent,
                    strokeWidth: 2,
                    nearShadow: style.studioShadow,
                    shadowDepth: 2,
                    slant: -0.12
                )
                .padding(.leading, -6)
                .padding(.vertical, -6)
                Text("SOUND FX MIXING CONSOLE")
                    .font(BMovie.Typography.tagline)
                    .foregroundStyle(BMovie.Palette.mutedText)
            }
            Spacer(minLength: 0)
            Image(systemName: style.symbolName)
                .font(.title2.weight(.black))
                .foregroundStyle(style.studioAccent)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var advancedSection: some View {
        VStack(alignment: .leading, spacing: BMovie.Spacing.s) {
            Button {
                withAnimation(.snappy(duration: 0.25)) {
                    isAdvancedExpanded.toggle()
                }
            } label: {
                HStack(spacing: BMovie.Spacing.s) {
                    Image(systemName: "film.stack")
                        .font(.subheadline.weight(.bold))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("進階剪接設定")
                            .font(.subheadline.weight(.heavy))
                        if !isAdvancedExpanded {
                            Text(advancedSummary)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(BMovie.Palette.mutedText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down")
                        .font(.subheadline.weight(.black))
                        .rotationEffect(.degrees(isAdvancedExpanded ? 180 : 0))
                }
                .foregroundStyle(BMovie.Palette.paper)
                .padding(.horizontal, BMovie.Spacing.m)
                .frame(maxWidth: .infinity, minHeight: BMovie.minimumTapSize, alignment: .leading)
                .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(style.studioAccent.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isAdvancedExpanded ? "已展開" : "已收合")

            if isAdvancedExpanded {
                VStack(alignment: .leading, spacing: BMovie.Spacing.m) {
                    advanced
                }
                .padding(BMovie.Spacing.m)
                .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}

/// LED 數字顯示窗（音量／秒數）。
struct LEDReadout: View {
    let text: String
    let accent: Color

    var body: some View {
        Text(text)
            .font(.callout.weight(.heavy).monospacedDigit())
            .foregroundStyle(accent)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .frame(minWidth: 62, alignment: .trailing)
            .background(Color.black, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(accent.opacity(0.4), lineWidth: 1))
    }
}

/// 音軌圖示：主題色漫畫方塊。
private struct ChannelIcon: View {
    let symbol: String
    let accent: Color

    var body: some View {
        Image(systemName: symbol)
            .font(.title3.weight(.black))
            .foregroundStyle(BMovie.Palette.coal)
            .frame(width: 44, height: 44)
            .background(accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.black, lineWidth: 2.5))
            .rotationEffect(.degrees(-4))
            .accessibilityHidden(true)
    }
}

/// 音軌外框（名稱、圖示、數值與控制項）。
private struct ChannelStripFrame<Control: View>: View {
    let name: String
    let symbol: String
    let accent: Color
    let readout: String
    let warning: String?
    @ViewBuilder let control: Control

    var body: some View {
        HStack(alignment: .center, spacing: BMovie.Spacing.m) {
            ChannelIcon(symbol: symbol, accent: accent)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .center, spacing: BMovie.Spacing.s) {
                    Text(name)
                        .font(.headline.weight(.black))
                        .foregroundStyle(BMovie.Palette.paper)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Spacer(minLength: 0)
                    LEDReadout(text: readout, accent: accent)
                }
                control
                if let warning {
                    Label(warning, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(BMovie.Palette.explosionYellow)
                }
            }
        }
        .padding(10)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
    }
}

/// 可調音量的音軌。Slider 直接綁定呼叫端提供的 Binding 與範圍，數值不做任何轉換。
struct MixerChannelStrip: View {
    let name: String
    let symbol: String
    let accent: Color
    @Binding var value: Double
    let range: ClosedRange<Double>
    var format: String = "%.0f%%"
    var scale: Double = 100
    var warning: String?

    var body: some View {
        ChannelStripFrame(
            name: name,
            symbol: symbol,
            accent: accent,
            readout: String(format: format, value * scale),
            warning: warning
        ) {
            Slider(value: $value, in: range)
                .tint(accent)
                .accessibilityLabel("\(name) 音量")
                .accessibilityValue(String(format: format, value * scale))
        }
    }
}

/// 固定音量的音軌（該風格的音量為預設組合，不可調整）：以電平表呈現。
struct FixedMixerChannel: View {
    let name: String
    let symbol: String
    let accent: Color
    /// 0...1
    let level: Double
    var warning: String?

    var body: some View {
        ChannelStripFrame(
            name: name,
            symbol: symbol,
            accent: accent,
            readout: String(format: "%.0f%%", level * 100),
            warning: warning
        ) {
            HStack(spacing: BMovie.Spacing.s) {
                LevelMeter(level: level, accent: accent)
                Text("固定")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(BMovie.Palette.mutedText)
            }
            .frame(minHeight: 28)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(name) 音量 \(Int((level * 100).rounded()))%，固定")
    }
}

/// 分段式電平表。
private struct LevelMeter: View {
    let level: Double
    let accent: Color
    private let segments = 16

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<segments, id: \.self) { index in
                let lit = Double(index) < level * Double(segments)
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(lit ? segmentColor(index) : Color.white.opacity(0.1))
                    .frame(height: 10)
            }
        }
        .accessibilityHidden(true)
    }

    private func segmentColor(_ index: Int) -> Color {
        let ratio = Double(index) / Double(segments)
        if ratio > 0.85 { return BMovie.Palette.fireRed }
        if ratio > 0.65 { return BMovie.Palette.explosionYellow }
        return accent
    }
}

/// 進階區的可調參數列（秒數）。Slider 直接綁定呼叫端的 Binding 與範圍。
struct AdvancedParameterSlider: View {
    let title: String
    let caption: String
    let accent: Color
    @Binding var value: Double
    let range: ClosedRange<Double>
    var format: String = "%.1f 秒"

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .font(.subheadline.weight(.heavy))
                        .foregroundStyle(BMovie.Palette.paper)
                    Text(caption)
                        .font(.caption2)
                        .foregroundStyle(BMovie.Palette.mutedText)
                }
                Spacer(minLength: 0)
                LEDReadout(text: String(format: format, value), accent: accent)
            }
            Slider(value: $value, in: range)
                .tint(accent)
                .accessibilityLabel(title)
                .accessibilityValue(String(format: format, value))
        }
    }
}

/// 進階區的固定參數列。
struct AdvancedParameterRow: View {
    let title: String
    let caption: String
    let accent: Color
    let valueText: String

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.subheadline.weight(.heavy))
                    .foregroundStyle(BMovie.Palette.paper)
                Text(caption)
                    .font(.caption2)
                    .foregroundStyle(BMovie.Palette.mutedText)
            }
            Spacer(minLength: 0)
            LEDReadout(text: valueText, accent: accent)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 主要 CTA

/// B 級電影宣傳式主按鈕：爆炸黃 → 熔岩橘漸層、粗黑框、火焰紅＋黑色雙層硬邊陰影。
/// 文字使用煤黑色，在黃／橘底上維持高對比；最小高度 64pt。
struct DisasterCTAButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let depth: CGFloat = pressed ? 1 : 5
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

        configuration.label
            .foregroundStyle(BMovie.Palette.coal)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(
                shape.fill(
                    LinearGradient(
                        colors: [BMovie.Palette.explosionYellow, BMovie.Palette.lavaOrange],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            )
            .overlay(shape.strokeBorder(.black, lineWidth: 3))
            .background(shape.fill(BMovie.Palette.fireRed).offset(x: depth, y: depth))
            .background(shape.fill(Color.black).offset(x: depth * 1.8, y: depth * 1.8))
            .offset(x: pressed ? 4 : 0, y: pressed ? 4 : 0)
            .opacity(isEnabled ? 1 : 0.5)
            .animation(.spring(response: 0.2, dampingFraction: 0.65), value: pressed)
    }
}

/// CTA 按鈕內容：左側爆炸圖示＋海報標題＋副標。
struct DisasterCTALabel: View {
    let title: String
    let symbol: String
    var caption: String = "APPLY FX & EXPORT · 套用效果並匯出"

    var body: some View {
        HStack(spacing: BMovie.Spacing.m) {
            ZStack {
                ComicExplosion(spikes: 10)
                Image(systemName: symbol)
                    .font(.headline.weight(.black))
                    .foregroundStyle(BMovie.Palette.coal)
            }
            .frame(width: 46, height: 46)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(BMovie.Typography.posterCJK(21))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(caption)
                    .font(.caption2.weight(.heavy))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right.2")
                .font(.headline.weight(.black))
                .accessibilityHidden(true)
        }
        .padding(.horizontal, BMovie.Spacing.m)
        .padding(.vertical, BMovie.Spacing.s)
        .accessibilityElement(children: .combine)
    }
}

/// 低視覺層級的次要按鈕（重新錄影）：透明底＋虛線框，保留 44pt 觸控範圍。
struct LowKeyButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(BMovie.Palette.mutedText)
            .frame(maxWidth: .infinity, minHeight: BMovie.minimumTapSize)
            .overlay(
                RoundedRectangle(cornerRadius: BMovie.Radius.button, style: .continuous)
                    .strokeBorder(BMovie.Palette.mutedText.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            )
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : (isEnabled ? 1 : 0.45))
    }
}
