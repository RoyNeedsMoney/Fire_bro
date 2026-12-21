import SwiftUI

// MARK: - B 級電影海報設計系統
//
// 視覺規範：
// 1. 煤黑為底，爆炸黃負責「最重要的東西」（主標題、主要按鈕、選取狀態）。
// 2. 火焰紅／熔岩橘只做爆炸、火焰與強調，不拿來鋪大面積。
// 3. 爆炸、閃電、網點、顆粒都是「背景裝飾層」：一律不接收點擊、放在內容下方，
//    並且以靜態繪製為主，只有在使用者操作時才播放短暫的一次性動畫。
// 4. 陰影一律用「硬邊位移」模擬印刷錯版感，不使用昂貴的即時模糊。

enum BMovie {
    // MARK: 色彩

    enum Palette {
        /// 背景煤黑 #100F0E
        static let coal = Color(hex: 0x100F0E)
        /// 深色卡片 #241C19
        static let card = Color(hex: 0x241C19)
        /// 卡片描邊／分隔線
        static let cardEdge = Color(hex: 0x3A2E28)
        /// 爆炸黃 #F4D32E
        static let explosionYellow = Color(hex: 0xF4D32E)
        /// 火焰紅 #E83A25
        static let fireRed = Color(hex: 0xE83A25)
        /// 熔岩橘 #FF7628
        static let lavaOrange = Color(hex: 0xFF7628)
        /// 邪典紫 #7138A8
        static let cultPurple = Color(hex: 0x7138A8)
        /// 文字白 #F8F4E9
        static let paper = Color(hex: 0xF8F4E9)
        /// 輔助文字 #BBAA8A
        static let mutedText = Color(hex: 0xBBAA8A)

        // 迷因風格的主題色
        static let romancePink = Color(hex: 0xFF5FA2)
        static let electricBlue = Color(hex: 0x38C8FF)
    }

    // MARK: 間距與圓角

    enum Spacing {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
        /// 首頁左右邊界
        static let screenEdge: CGFloat = 18
    }

    enum Radius {
        /// 卡片：有圓角但不圓潤，保留海報的硬朗感
        static let card: CGFloat = 12
        static let button: CGFloat = 12
        static let chip: CGFloat = 6
    }

    /// 最小觸控尺寸
    static let minimumTapSize: CGFloat = 44

    // MARK: 字體
    //
    // 全部使用系統字體（支援繁體中文的 PingFang TC），不依賴不存在的字型名稱。
    // 「海報字」只用在標題；按鈕與說明文字使用一般文字樣式，確保清楚易讀並支援動態字級。

    enum Typography {
        /// 英文海報標題：超粗＋窄體，像 80 年代電影海報的壓縮字
        static func posterLatin(_ size: CGFloat) -> Font {
            .system(size: size, weight: .black).width(.compressed)
        }

        /// 中文海報標題：系統中文字體的最粗字重
        static func posterCJK(_ size: CGFloat) -> Font {
            .system(size: size, weight: .black)
        }

        /// 小型英文標語（寬體、全大寫）
        static let tagline = Font.caption.weight(.heavy).width(.expanded)
        /// 區塊標題
        static let sectionTitle = posterLatin(30)
        /// 按鈕主要文字
        static let buttonTitle = Font.headline.weight(.heavy)
        /// 按鈕副標
        static let buttonCaption = Font.caption.weight(.semibold)
    }
}

extension Color {
    /// 以 0xRRGGBB 建立顏色。
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

// MARK: - 海報標題字

/// 漫畫式立體標題：粗黑描邊＋雙層硬邊陰影＋傾斜。
/// 描邊與陰影都是同一段文字往多個方向位移疊加，最後用 drawingGroup 壓成一張圖，避免逐層合成。
struct PosterText<Fill: ShapeStyle>: View {
    let text: String
    let font: Font
    let fill: Fill
    var strokeColor: Color = BMovie.Palette.coal
    var strokeWidth: CGFloat = 3
    /// 第一層陰影（貼近文字的彩色錯版）
    var nearShadow: Color = BMovie.Palette.fireRed
    /// 第二層陰影（較遠的深色立體面）
    var farShadow: Color = .black
    var shadowDepth: CGFloat = 3
    /// 傾斜量（負值往右傾）
    var slant: CGFloat = -0.16
    /// 最多行數（預設單行；電影片名可設為 2 行）
    var maxLines: Int = 1

    private static var outlineDirections: [CGSize] {
        (0..<8).map { step in
            let angle = Double(step) / 8 * 2 * .pi
            return CGSize(width: cos(angle), height: sin(angle))
        }
    }

    var body: some View {
        ZStack {
            silhouette(color: farShadow)
                .offset(x: shadowDepth * 2, y: shadowDepth * 2)
            silhouette(color: nearShadow)
                .offset(x: shadowDepth, y: shadowDepth)
            silhouette(color: strokeColor)
            Text(text)
                .font(font)
                .foregroundStyle(fill)
        }
        .multilineTextAlignment(.center)
        .lineLimit(maxLines)
        .minimumScaleFactor(0.5)
        .padding(strokeWidth + shadowDepth * 2)
        .drawingGroup()
        .modifier(SlantEffect(amount: slant))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }

    /// 文字加上描邊後的剪影
    private func silhouette(color: Color) -> some View {
        ZStack {
            ForEach(Array(Self.outlineDirections.enumerated()), id: \.offset) { _, direction in
                Text(text)
                    .font(font)
                    .foregroundStyle(color)
                    .offset(x: direction.width * strokeWidth, y: direction.height * strokeWidth)
            }
        }
    }
}

/// 以中線為軸的水平斜切，讓中、英文都能有「傾斜海報字」效果（中文字體沒有真正的斜體）。
struct SlantEffect: GeometryEffect {
    var amount: CGFloat

    var animatableData: CGFloat {
        get { amount }
        set { amount = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(a: 1, b: 0, c: amount, d: 1, tx: -amount * size.height / 2, ty: 0))
    }
}

// MARK: - 按鈕樣式

/// 通用的按下縮放回饋。
struct PressableButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.95

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// 漫畫面板式按鈕：實色底＋粗黑框＋硬邊位移陰影；按下時整顆「壓進」陰影裡。
struct PosterButtonStyle: ButtonStyle {
    enum Kind {
        /// 爆炸黃：主要操作
        case primary
        /// 深色卡片：次要操作
        case secondary
        /// 火焰紅：錄影
        case record
    }

    var kind: Kind = .primary
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let depth: CGFloat = pressed ? 1 : 4
        let shape = RoundedRectangle(cornerRadius: BMovie.Radius.button, style: .continuous)

        configuration.label
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity, minHeight: BMovie.minimumTapSize)
            .background(shape.fill(background))
            .overlay(shape.strokeBorder(border, lineWidth: 2.5))
            .background(
                shape
                    .fill(Color.black)
                    .offset(x: depth, y: depth)
            )
            .offset(x: pressed ? 3 : 0, y: pressed ? 3 : 0)
            .opacity(isEnabled ? 1 : 0.45)
            .animation(.spring(response: 0.2, dampingFraction: 0.65), value: pressed)
    }

    private var background: Color {
        switch kind {
        case .primary: BMovie.Palette.explosionYellow
        case .secondary: BMovie.Palette.card
        case .record: BMovie.Palette.fireRed
        }
    }

    private var foreground: Color {
        switch kind {
        case .primary: BMovie.Palette.coal
        case .secondary, .record: BMovie.Palette.paper
        }
    }

    private var border: Color {
        switch kind {
        case .primary, .record: .black
        case .secondary: BMovie.Palette.explosionYellow.opacity(0.45)
        }
    }
}

// MARK: - 形狀

/// 漫畫風星爆形狀，尖角長短交錯。
struct StarburstShape: Shape {
    let spikes: Int
    let innerRatio: CGFloat

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outerRadius = min(rect.width, rect.height) / 2
        let pointCount = spikes * 2
        var path = Path()

        for index in 0..<pointCount {
            let angle = Double(index) * .pi / Double(spikes) - .pi / 2
            let radius: CGFloat
            if index.isMultiple(of: 2) {
                radius = index.isMultiple(of: 4) ? outerRadius : outerRadius * 0.8
            } else {
                radius = outerRadius * innerRatio
            }
            let point = CGPoint(
                x: center.x + CGFloat(cos(angle)) * radius,
                y: center.y + CGFloat(sin(angle)) * radius
            )
            if index == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        path.closeSubpath()
        return path
    }
}

/// 鋸齒狀閃電形狀（以正規化座標描點）。
struct LightningBoltShape: Shape {
    func path(in rect: CGRect) -> Path {
        let points: [CGPoint] = [
            CGPoint(x: 0.62, y: 0.00),
            CGPoint(x: 0.12, y: 0.55),
            CGPoint(x: 0.45, y: 0.55),
            CGPoint(x: 0.28, y: 1.00),
            CGPoint(x: 0.90, y: 0.38),
            CGPoint(x: 0.56, y: 0.38),
            CGPoint(x: 0.80, y: 0.00)
        ]
        var path = Path()
        for (index, point) in points.enumerated() {
            let mapped = CGPoint(x: rect.minX + point.x * rect.width, y: rect.minY + point.y * rect.height)
            if index == 0 {
                path.move(to: mapped)
            } else {
                path.addLine(to: mapped)
            }
        }
        path.closeSubpath()
        return path
    }
}

/// 三層漫畫爆炸（紅 → 橘 → 黃 → 白芯）。靜態，不含動畫。
struct ComicExplosion: View {
    var spikes: Int = 12

    var body: some View {
        ZStack {
            StarburstShape(spikes: spikes, innerRatio: 0.55)
                .fill(Color.black)
                .scaleEffect(1.06)
            StarburstShape(spikes: spikes, innerRatio: 0.55)
                .fill(BMovie.Palette.fireRed)
            StarburstShape(spikes: max(spikes - 2, 6), innerRatio: 0.55)
                .fill(BMovie.Palette.lavaOrange)
                .scaleEffect(0.72)
                .rotationEffect(.degrees(14))
            StarburstShape(spikes: max(spikes - 4, 6), innerRatio: 0.58)
                .fill(BMovie.Palette.explosionYellow)
                .scaleEffect(0.46)
            Circle()
                .fill(BMovie.Palette.paper)
                .scaleEffect(0.16)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - 背景質感（全部為靜態 Canvas，只在尺寸改變時重繪）

/// 可重現的雜湊亂數，回傳 0...1。
private func posterNoise(_ a: Int, _ b: Int) -> CGFloat {
    var x = UInt64(bitPattern: Int64(a &* 73_856_093 ^ b &* 19_349_663))
    x ^= x >> 33
    x &*= 0xff51_afd7_ed55_8ccd
    x ^= x >> 33
    x &*= 0xc4ce_b9fe_1a85_ec53
    x ^= x >> 33
    return CGFloat(x % 10_000) / 10_000
}

/// 漫畫網點：點的大小由焦點往外遞減。
struct HalftoneField: View {
    var color: Color
    var spacing: CGFloat = 9
    var maxDotRadius: CGFloat = 2.6
    var focus: UnitPoint = .topTrailing
    /// 焦點影響範圍（相對於畫面對角線）
    var reach: CGFloat = 0.7

    var body: some View {
        Canvas { context, size in
            let focusPoint = CGPoint(x: focus.x * size.width, y: focus.y * size.height)
            let maxDistance = hypot(size.width, size.height) * reach
            var dots = Path()
            var row = 0
            var y: CGFloat = 0
            while y <= size.height + spacing {
                // 隔行錯位，形成印刷網點的斜向排列
                var x: CGFloat = row.isMultiple(of: 2) ? 0 : spacing / 2
                while x <= size.width + spacing {
                    let distance = hypot(x - focusPoint.x, y - focusPoint.y)
                    let strength = max(0, 1 - distance / maxDistance)
                    let radius = maxDotRadius * strength
                    if radius > 0.35 {
                        dots.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
                    }
                    x += spacing
                }
                y += spacing
                row += 1
            }
            context.fill(dots, with: .color(color))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 老電影海報的印刷顆粒。
struct FilmGrain: View {
    var density: CGFloat = 0.0035
    var opacity: Double = 0.10

    var body: some View {
        Canvas { context, size in
            let count = Int(size.width * size.height * density)
            var light = Path()
            var dark = Path()
            for index in 0..<count {
                let x = posterNoise(index, 1) * size.width
                let y = posterNoise(index, 2) * size.height
                let radius = 0.4 + posterNoise(index, 3) * 0.9
                let rect = CGRect(x: x, y: y, width: radius, height: radius)
                if index.isMultiple(of: 3) {
                    dark.addEllipse(in: rect)
                } else {
                    light.addEllipse(in: rect)
                }
            }
            context.fill(light, with: .color(BMovie.Palette.paper.opacity(opacity)))
            context.fill(dark, with: .color(.black.opacity(opacity * 2.5)))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 漫畫衝擊線：由中心向外放射的楔形。
struct SpeedLines: View {
    var color: Color
    var center: UnitPoint = .center
    var count: Int = 44
    /// 從中心空出的半徑（相對於短邊）
    var innerRadius: CGFloat = 0.3

    var body: some View {
        Canvas { context, size in
            let origin = CGPoint(x: center.x * size.width, y: center.y * size.height)
            let outer = hypot(size.width, size.height)
            let inner = min(size.width, size.height) * innerRadius
            var wedges = Path()
            for index in 0..<count {
                let base = Double(index) / Double(count) * 2 * .pi
                let jitter = Double(posterNoise(index, 7)) * 0.05
                let halfWidth = 0.006 + Double(posterNoise(index, 8)) * 0.018
                let start = inner * (0.8 + posterNoise(index, 9) * 0.6)
                let a1 = base + jitter - halfWidth
                let a2 = base + jitter + halfWidth
                wedges.move(to: CGPoint(x: origin.x + cos(base + jitter) * start, y: origin.y + sin(base + jitter) * start))
                wedges.addLine(to: CGPoint(x: origin.x + cos(a1) * outer, y: origin.y + sin(a1) * outer))
                wedges.addLine(to: CGPoint(x: origin.x + cos(a2) * outer, y: origin.y + sin(a2) * outer))
                wedges.closeSubpath()
            }
            context.fill(wedges, with: .color(color))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 首頁整體背景：煤黑＋上方熔岩餘燼光＋衝擊線＋網點＋顆粒。整層為靜態，不耗電。
struct PosterBackdrop: View {
    var body: some View {
        ZStack {
            BMovie.Palette.coal

            // 上方像爆炸剛結束的餘燼光（漸層而非模糊，成本極低）
            RadialGradient(
                colors: [BMovie.Palette.lavaOrange.opacity(0.32), BMovie.Palette.fireRed.opacity(0.12), .clear],
                center: UnitPoint(x: 0.5, y: 0.16),
                startRadius: 10,
                endRadius: 420
            )

            // 底部一點邪典紫，讓畫面不只有紅黃
            RadialGradient(
                colors: [BMovie.Palette.cultPurple.opacity(0.22), .clear],
                center: UnitPoint(x: 0.1, y: 1.0),
                startRadius: 0,
                endRadius: 380
            )

            SpeedLines(color: BMovie.Palette.explosionYellow.opacity(0.05), center: UnitPoint(x: 0.5, y: 0.2))

            HalftoneField(color: BMovie.Palette.fireRed.opacity(0.22), focus: .topTrailing, reach: 0.45)
            HalftoneField(color: BMovie.Palette.cultPurple.opacity(0.28), focus: .bottomLeading, reach: 0.4)

            FilmGrain()
        }
        .drawingGroup()
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - 一次性爆炸回饋

/// 觸發時跳出一顆「POW!」爆炸然後消失，結束後回到完全透明的穩定狀態。
/// 開啟「減少動態效果」時不播放。
struct ImpactBurst: View {
    let trigger: Int
    var word: String = "POW!"
    var size: CGFloat = 86

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Values {
        var scale: CGFloat = 0.2
        var opacity: Double = 0
        var rotation: Double = -20
    }

    var body: some View {
        let hidesBurst = reduceMotion
        ZStack {
            ComicExplosion(spikes: 10)
            Text(word)
                .font(BMovie.Typography.posterLatin(size * 0.26))
                .foregroundStyle(BMovie.Palette.coal)
                .rotationEffect(.degrees(-8))
        }
        .frame(width: size, height: size)
        .keyframeAnimator(initialValue: Values(), trigger: trigger) { content, value in
            content
                .scaleEffect(value.scale)
                .rotationEffect(.degrees(value.rotation))
                .opacity(hidesBurst ? 0 : value.opacity)
        } keyframes: { _ in
            KeyframeTrack(\.scale) {
                SpringKeyframe(1.15, duration: 0.22, spring: .bouncy)
                LinearKeyframe(1.0, duration: 0.2)
                LinearKeyframe(1.3, duration: 0.18)
                LinearKeyframe(0.2, duration: 0.01)
            }
            KeyframeTrack(\.opacity) {
                LinearKeyframe(1, duration: 0.06)
                LinearKeyframe(1, duration: 0.38)
                LinearKeyframe(0, duration: 0.16)
                LinearKeyframe(0, duration: 0.01)
            }
            KeyframeTrack(\.rotation) {
                SpringKeyframe(6, duration: 0.3, spring: .bouncy)
                LinearKeyframe(10, duration: 0.3)
                LinearKeyframe(-20, duration: 0.01)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 電影場記板的黑黃斜紋條。
struct ClapperStripes: View {
    var stripeWidth: CGFloat = 16

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(BMovie.Palette.coal))
            var stripes = Path()
            var x: CGFloat = -size.height
            while x < size.width + size.height {
                stripes.move(to: CGPoint(x: x, y: size.height))
                stripes.addLine(to: CGPoint(x: x + size.height, y: 0))
                stripes.addLine(to: CGPoint(x: x + size.height + stripeWidth, y: 0))
                stripes.addLine(to: CGPoint(x: x + stripeWidth, y: size.height))
                stripes.closeSubpath()
                x += stripeWidth * 2
            }
            context.fill(stripes, with: .color(BMovie.Palette.explosionYellow))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
